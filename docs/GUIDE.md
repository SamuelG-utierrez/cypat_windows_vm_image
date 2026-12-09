# Building the practice VM

Build one Windows 11 VM in VMware Workstation Pro, save two snapshots (Clean and Vulnerable), and revert to Vulnerable before every run of your hardening script.

**Target difficulty:** a state round, leaning toward semifinals. The scenario has 62 scored items (3 forensics questions, 52 fixes, 7 README tasks) plus penalty traps. That is more than most real rounds on purpose: a script that clears it should handle a semifinal image. Penalties only count mistakes your script makes (see step 6).

## The loop

1. Revert to the **Vulnerable** snapshot.
2. Run your hardening script.
3. Run `check\check.ps1` and note what was missed or broken.
4. Fix the script on the host.
5. Go back to step 1.

## 1. What you need

| Item | Details |
| --- | --- |
| VMware Workstation Pro | Free for personal use. Download from the Broadcom Support Portal with a free Broadcom account (My Downloads > Free Software Downloads > Workstation Pro). No license key. |
| Windows 11 ISO | Windows 11 Pro, or the 90-day Windows 11 Enterprise evaluation. Not Home: it has no secpol.msc or gpedit.msc. |
| Host PC | 16 GB RAM or more, about 80 GB free disk, VT-x/AMD-V on in the BIOS. |

Windows 10 reached end of support in October 2025, so start with Windows 11.

## 2. Create the VM and install Windows

### Option A: automatic install (recommended)

`unattend/autounattend.iso` answers every Windows installer question for you. Use it with the regular Windows 11 ISO from Microsoft's download page; it installs Windows 11 Pro (not activated, which is fine for practice). See [autounattend.xml](../unattend/autounattend.xml) for exactly what it does.

1. **File > New Virtual Machine > Typical**. Choose **I will install the operating system later**, then guest OS **Windows 11 x64**.
2. On the encryption page choose **Only the files needed to support a TPM are encrypted** and set a password you will remember.
3. 2 CPUs, 4 to 8 GB RAM, 60 GB disk stored as a single file. Finish, but don't power on yet.
4. Open **VM Settings**:
   - **CD/DVD**: **Use ISO image file**, pick your Windows 11 ISO.
   - **Add > CD/DVD Drive**: VMware Tools' `windows.iso`, usually `C:\Program Files (x86)\VMware\VMware Workstation\windows.iso`.
   - **Add > CD/DVD Drive**: `unattend\autounattend.iso` from this repo.
   - **Options > Advanced**: firmware **UEFI**, **Enable secure boot** ticked.
   - **Network Adapter**: **NAT**. Never Bridged: the seeded VM has open shares and no firewall.
5. Power on, click inside the VM window, and press a key when it says **Press any key to boot from CD or DVD**. If you miss it, use **VM > Power > Reset** and try again.
6. **Press a key only that first time.** Setup restarts the VM a few times; leave those prompts alone or setup starts over and wipes the disk again.
7. Wait about 20 to 30 minutes. Windows installs, creates **cpadmin** (password `Cypat-Practice1`), signs in once, installs VMware Tools and restarts. The Tools step logs to `C:\Windows\Temp\cypat-firstlogon.log`.
8. Sign in as cpadmin and run Windows Update until nothing is left, then pause updates.
9. Disconnect all three discs (in **VM Settings**, untick **Connected** and **Connect at power on** for each CD/DVD drive), or every boot shows the "Press any key" prompt again.

To change the computer name, password or time zone, edit `unattend/autounattend.xml`, then run `unattend/build-iso.ps1` on your Windows PC to rebuild the ISO.

### Option B: manual install

1. **File > New Virtual Machine > Typical**, choose the ISO, guest OS **Windows 11 x64**.
2. On the encryption page choose **Only the files needed to support a TPM are encrypted** and set a password you will remember.
3. 2 CPUs, 4 to 8 GB RAM, 60 GB disk stored as a single file.
4. **VM Settings > Options > Advanced**: firmware **UEFI**, **Enable secure boot** ticked.
5. Network adapter **NAT**. Never Bridged: the seeded VM has open shares and no firewall.
6. Install Windows (Pro or Enterprise edition).
7. Create a **local** account named `cpadmin`. On Pro/Enterprise use **Set up for work or school > Sign-in options > Domain join instead**, or use Option A. (`oobe\bypassnro` and `start ms-cxh:localonly` are being removed by Microsoft.)
8. Install **VMware Tools** (VM menu > Install VMware Tools) and reboot.
9. Run Windows Update until nothing is left, then pause updates.

## 3. Snapshot: Clean

Shut down fully, then **VM > Snapshot > Take Snapshot** named `Clean - updated, Tools installed`.

## 4. Share the repo into the VM

**VM Settings > Options > Shared Folders > Always enabled**, add this repo's folder **read-only**. Inside the VM it appears under `\\vmware-host\Shared Folders\`. Do this before the Vulnerable snapshot so it survives every revert.

## 5. Seed the scenario

Inside the VM, signed in as cpadmin:

1. Turn off **Tamper Protection** in Windows Security, or Defender will undo some changes.
2. Copy the `seed` and `scenario` folders to `C:\seed-tmp\` (the scripts read `scenario` next to `seed`).
3. In an admin PowerShell window:

   ```powershell
   Set-ExecutionPolicy Bypass -Scope Process -Force
   C:\seed-tmp\seed\seed-core.ps1
   C:\seed-tmp\seed\seed-advanced.ps1        # optional: -FirefoxVersion 128.0
   ```

4. Copy the SHA256 the advanced script prints into your notes (forensics Q3).
5. Delete `C:\seed-tmp`, reboot, and confirm Defender real-time protection is still off.

`seed-advanced.ps1` also copies `scenario\README.txt` and the three forensics questions to the Public Desktop.

See [ANSWER_KEY.md](ANSWER_KEY.md) for every planted item.

## 6. Record the baseline

Still before the snapshot, in an admin PowerShell window:

```powershell
& '\\vmware-host\Shared Folders\cypat_windows_vm_image\check\check.ps1' -Baseline
```

This records what is in place before any hardening, and the record is saved in the snapshot. Later runs then:

- give a penalty only when something that was in place at baseline is broken, so a default setting or something the seed missed never costs points
- skip any scored item the seed failed to plant, so you never get free points

It should say all 62 items are vulnerable. If it lists items that are already fixed, re-run that seed step and record again with `-Baseline -Force`.

## 7. Snapshot: Vulnerable

Shut down, then take a snapshot named `Vulnerable - scenario 1`.

## 8. Each test run

1. **VM > Snapshot > Revert to Snapshot** > `Vulnerable - scenario 1`, power on, sign in as cpadmin.
2. Answer the forensics questions first, as you would in a round.
3. Run your hardening script from the shared folder in an admin PowerShell window.
4. Reboot once (UAC and feature changes need it) and confirm you can still sign in.
5. Run `& '\\vmware-host\Shared Folders\cypat_windows_vm_image\check\check.ps1'` for a score and penalty list.
6. Copy any logs out, fix the script on the host, revert, repeat.

From the host you can also script reverts:

```
vmrun revertToSnapshot "<path>\Win11.vmx" "Vulnerable - scenario 1"
vmrun start "<path>\Win11.vmx"
```

## Tips

- **Forensics first.** Your script should not delete users, tasks or the backdoor before the forensics questions are answered, or the evidence is gone.
- **Watch lockouts.** If the script changes cpadmin's password or turns on lockout, log the new password. A revert always gets you back.
- **Disk use.** Delete scenario snapshots you no longer need in the Snapshot Manager (Ctrl+M).
- **More scenarios.** Revert to Clean, edit the seed scripts (new names, different services), and snapshot as `Vulnerable - scenario 2`. This checks that your script reads the README instead of hard-coding names.
