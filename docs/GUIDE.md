# Building the practice VM

Build one Windows 11 VM in VMware Workstation Pro with the scenario planted, snapshot it as `Vulnerable - scenario 1`, and revert to that snapshot before every run of your hardening script. [One command](#one-command-recommended) does all of it; [By hand](#by-hand) does the same in steps.

**Target difficulty:** a state round, leaning toward semifinals. The scenario has 83 scored items (4 forensics questions, 71 fixes, 8 README tasks) plus penalty traps. That is more than most real rounds on purpose: a script that clears it should handle a semifinal image. Penalties only count mistakes your script makes (see [Record the baseline](#5-record-the-baseline)).

## The loop

1. Revert to the **Vulnerable** snapshot.
2. Run your hardening script.
3. Run `check\check.ps1` and note what was missed or broken.
4. Fix the script on the host.
5. Go back to step 1.

## What you need

| Item | Details |
| --- | --- |
| VMware Workstation Pro | Free for personal use. Download from the Broadcom Support Portal with a free Broadcom account (My Downloads > Free Software Downloads > Workstation Pro). No license key. |
| Windows 11 ISO | The regular multi-edition ISO from [Microsoft](https://www.microsoft.com/software-download/windows11) (installed as Windows 11 Pro), or the 90-day Windows 11 Enterprise evaluation. Not Home: it has no secpol.msc or gpedit.msc. The one-command build finds the ISO in Downloads or on the Desktop, or opens the download page for you. |
| Host PC | 16 GB RAM or more, about 80 GB free disk, VT-x/AMD-V on in the BIOS. |

Windows 10 reached end of support in October 2025, so start with Windows 11.

## One command (recommended)

`build-vm.ps1` builds the whole VM, the same way `build-vm.ps1` in cypat_windows_server_vm builds the server image: it creates the VM, installs Windows 11, VMware Tools and Windows updates, plants the scenario, records the baseline and takes the snapshot.

1. Install VMware Workstation Pro.
2. Download this repo (**Code > Download ZIP**) and extract it, for example to your Desktop. If your hardening script's folder (`Cypat_windows_script`) is next to it, the VM gets that folder too.
3. Optional: download the Windows 11 ISO now from [Microsoft](https://www.microsoft.com/software-download/windows11) (**Windows 11 (multi-edition ISO for x64 devices)**, **English (United States)**) into Downloads. If you skip this, the script opens that page and waits for the download to finish.
4. Open PowerShell in the repo folder (in File Explorer, click the address bar, type `powershell` and press Enter) and run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\build-vm.ps1
   ```

5. About 15 to 30 minutes in, the window says **ACTION NEEDED**. In the VM, Windows Security is open on **Virus & threat protection settings**: switch **Tamper Protection** to **Off** and click **Yes**. That is the only thing you do, because Windows doesn't let a script turn it off.
6. Leave it running. It takes about 1 to 2 hours, mostly Windows updates. The VM restarts several times and shuts itself down at the end.

When it finishes, the VM has the snapshot `Vulnerable - scenario 1` and is starting up. Sign in as **cpadmin** with a blank password (a blank password is one of the planted problems). `build-info.txt` in the VM's folder (`Documents\Virtual Machines\CyberPatriot Practice - Windows 11`) has the details, including any scored item the seed failed to plant.

| Option | What it does |
| --- | --- |
| `-IsoPath <file>` | Use this Windows 11 ISO instead of searching for one |
| `-SkipUpdates` | Don't install Windows updates in the VM (saves 30 to 60 minutes) |
| `-Edition Eval` | For the Windows 11 Enterprise evaluation ISO. Picked automatically when the file name contains "EVAL" |
| `-ScriptFolder <folder>` | Share this hardening script folder into the VM, read-only |
| `-VmFolder <folder>` | Build the VM somewhere else, for example to keep a second scenario |
| `-MemoryMB`, `-Cpus`, `-DiskGB` | VM size. Defaults: 4096, 2, 64 |

How it differs from building by hand:

- **BIOS instead of UEFI.** The VM then boots the install disc without the "Press any key" prompt. Windows 11 setup is told to skip its TPM and Secure Boot checks, so the VM has no TPM. Nothing in the scenario or the checker uses one.
- **No Clean snapshot.** To make a different scenario, edit the seed scripts and run `build-vm.ps1 -VmFolder <new folder>`.
- **Shared folders are set up for you**, read-only: `\\vmware-host\Shared Folders\cypat_windows_vm_image` (this repo) and `\\vmware-host\Shared Folders\Cypat_windows_script` (if it was found).
- cpadmin's password is `Cypat-Practice1` during the build, until `seed-core.ps1` blanks it.

If something goes wrong:

- **The PowerShell window was closed.** The VM still finishes by itself and shuts down. Then, in **VM Settings**, remove the three CD/DVD drives, delete the `build` folder in the VM's folder, and take a snapshot named `Vulnerable - scenario 1`.
- **"BUILD STOPPED" in the VM.** The message says why, and `C:\CypatBuild\build.log` in the VM has the details. For most steps, restarting the VM tries the step again.
- **Windows Setup stops with an error or a question.** Delete the VM (**Manage > Delete from Disk**), check that the ISO is the regular Windows 11 ISO from Microsoft, and run the command again, or build by hand.
- **"A VM already exists".** Delete the old one in VMware, or pass `-VmFolder`.

## By hand

### 1. Create the VM and install Windows

#### Option A: automatic install with the answer file

`unattend/autounattend.iso` answers every Windows installer question for you. Use it with the regular Windows 11 ISO from Microsoft's download page; it installs Windows 11 Pro (not activated, which is fine for practice). See [autounattend.xml](../unattend/autounattend.xml) for exactly what it does.

1. **File > New Virtual Machine > Typical**. Choose **I will install the operating system later**, then guest OS **Windows 11 x64**.
2. On the encryption page choose **Only the files needed to support a TPM are encrypted** and set a password you will remember.
3. 2 CPUs, 4 to 8 GB RAM, 64 GB disk stored as a single file. Finish, but don't power on yet.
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

#### Option B: manual install

1. **File > New Virtual Machine > Typical**, choose the ISO, guest OS **Windows 11 x64**.
2. On the encryption page choose **Only the files needed to support a TPM are encrypted** and set a password you will remember.
3. 2 CPUs, 4 to 8 GB RAM, 64 GB disk stored as a single file.
4. **VM Settings > Options > Advanced**: firmware **UEFI**, **Enable secure boot** ticked.
5. Network adapter **NAT**. Never Bridged: the seeded VM has open shares and no firewall.
6. Install Windows (Pro or Enterprise edition).
7. Create a **local** account named `cpadmin`. On Pro/Enterprise use **Set up for work or school > Sign-in options > Domain join instead**, or use Option A. (`oobe\bypassnro` and `start ms-cxh:localonly` are being removed by Microsoft.)
8. Install **VMware Tools** (VM menu > Install VMware Tools) and reboot.
9. Run Windows Update until nothing is left, then pause updates.

### 2. Snapshot: Clean

Shut down fully, then **VM > Snapshot > Take Snapshot** named `Clean - updated, Tools installed`.

### 3. Share the repo into the VM

**VM Settings > Options > Shared Folders > Always enabled**, add this repo's folder **read-only**. Inside the VM it appears under `\\vmware-host\Shared Folders\`. Do this before the Vulnerable snapshot so it survives every revert.

### 4. Seed the scenario

Inside the VM, signed in as cpadmin:

1. Turn off **Tamper Protection** in Windows Security, or Defender will undo some changes.
2. Copy the `seed` and `scenario` folders to `C:\seed-tmp\` (the scripts read `scenario` next to `seed`).
3. In an admin PowerShell window:

   ```powershell
   Set-ExecutionPolicy Bypass -Scope Process -Force
   C:\seed-tmp\seed\seed-core.ps1
   C:\seed-tmp\seed\seed-advanced.ps1        # optional: -FirefoxVersion 128.0
   C:\seed-tmp\seed\seed-extra.ps1
   ```

4. Copy the SHA256 the advanced script prints into your notes (forensics Q3).
5. Delete `C:\seed-tmp`, reboot, and confirm Defender real-time protection is still off.

`seed-advanced.ps1` also copies `scenario\README.txt` and the three forensics questions to the Public Desktop.

See [ANSWER_KEY.md](ANSWER_KEY.md) for every planted item.

### 5. Record the baseline

Still before the snapshot, in an admin PowerShell window:

```powershell
powershell -ExecutionPolicy Bypass -File "\\vmware-host\Shared Folders\cypat_windows_vm_image\check\check.ps1" -Baseline
```

This records what is in place before any hardening, and the record is saved in the snapshot. Later runs then:

- give a penalty only when something that was in place at baseline is broken, so a default setting or something the seed missed never costs points
- skip any scored item the seed failed to plant, so you never get free points

It should say all 83 items are vulnerable. If it lists items that are already fixed, re-run that seed step and record again with `-Baseline -Force`.

### 6. Snapshot: Vulnerable

Shut down, then take a snapshot named `Vulnerable - scenario 1`.

## Each test run

1. **VM > Snapshot > Revert to Snapshot** > `Vulnerable - scenario 1`, power on, sign in as cpadmin.
2. Answer the forensics questions first, as you would in a round.
3. Run your hardening script from the shared folder in an admin PowerShell window.
4. Reboot once (UAC and feature changes need it) and confirm you can still sign in.
5. Run `powershell -ExecutionPolicy Bypass -File "\\vmware-host\Shared Folders\cypat_windows_vm_image\check\check.ps1"` in an admin PowerShell window for a score and penalty list. Windows 11 blocks scripts by default, so leave in `-ExecutionPolicy Bypass`.
6. Copy any logs out, fix the script on the host, revert, repeat.

From the host you can also script reverts:

```
vmrun revertToSnapshot "<path>\<name>.vmx" "Vulnerable - scenario 1"
vmrun start "<path>\<name>.vmx"
```

`vmrun.exe` is in the VMware Workstation folder. The one-command build's VM is `Documents\Virtual Machines\CyberPatriot Practice - Windows 11\CyberPatriot Practice - Windows 11.vmx`.

## Adding more items

Put new items in a new seed layer, the way `seed-extra.ps1` adds to the first two, instead of editing an existing seed script, and give every new check a new ID. These rules keep the earlier items safe:

- Don't touch the scenario's existing users (passwords, flags or groups), Defender, the hosts file, Remote Desktop, Print Spooler, Firefox, or the files in Public Music, Videos and Desktop. Setting a password after `seed-core.ps1` has run, for example, makes items 4 to 6 look fixed.
- Create a registry key only when it is missing: `New-Item -Force` on an existing key wipes its other values.
- For a user right, write only the right you change, the way `seed-extra.ps1` does, never a whole exported policy.
- List the new layer's item IDs in `tests/regression.ps1` and add their fixes to `tests/solve.ps1`.

The GitHub check then proves it on every push. It seeds a throwaway Windows machine, records the baseline before and after the new layer, and fails if any earlier item or protected item changed or anything did not plant. It then runs `solve.ps1` and fails unless every item can be fixed without a penalty. A VM seeded before a layer existed skips that layer's items when scoring, so pulling new items never changes its score.

## Tips

- **Forensics first.** Your script should not delete users, tasks or the backdoor before the forensics questions are answered, or the evidence is gone.
- **Watch lockouts.** If the script changes cpadmin's password or turns on lockout, log the new password. A revert always gets you back.
- **Check that uninstalls finish.** winget reports success as soon as an uninstaller hands off to a temporary copy of itself. On the GitHub runner, qBittorrent's silent uninstall (the one winget runs) then stopped at an "Installer Language" dialog and never finished, so have your script confirm the program has left Programs and Features.
- **Disk use.** Delete scenario snapshots you no longer need in the Snapshot Manager (Ctrl+M).
- **More scenarios.** Edit the seed scripts (new names, different services), then either run `build-vm.ps1 -VmFolder <new folder>` or, in a VM built by hand, revert to Clean and seed again. Snapshot it as `Vulnerable - scenario 2`. This checks that your script reads the README instead of hard-coding names.
