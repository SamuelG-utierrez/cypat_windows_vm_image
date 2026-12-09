# CyberPatriot Windows practice VM

Builds a CyberPatriot-style Windows 11 practice VM in VMware Workstation with one command, at roughly state-round difficulty leaning toward semifinals, plus a checker that scores your hardening script against it.

> **Only run the seed scripts inside a disposable VM.** They deliberately weaken Windows: blank passwords, firewall off, Defender off, open shares, a fake backdoor service. Everything they plant is a harmless stand-in, but never run them on a real computer.

## Layout

| Path | What it is |
| --- | --- |
| `build-vm.ps1` | **Run this on your PC.** Creates the VM, installs Windows 11, plants the scenario, records the baseline and takes the snapshot |
| `vm/guest-build.ps1` | The part of the build that runs inside the VM (build-vm.ps1 puts it there) |
| [docs/GUIDE.md](docs/GUIDE.md) | The one-command build, the same steps by hand, and the test loop |
| [docs/ANSWER_KEY.md](docs/ANSWER_KEY.md) | All 83 scored items and the penalties |
| `seed/seed-core.ps1` | Core layer: users, policies, services, features, firewall, Defender, shares, software, files, persistence |
| `seed/seed-advanced.ps1` | State/semifinal layer: user rights, LSA and RDP options, disguised backdoor, encoded task, hidden files, outdated required Firefox; also places the README and forensics questions |
| `seed/seed-extra.ps1` | Extra layer: hidden and built-in admin accounts, Sticky Keys and startup persistence, network security options, more services, features and software; forensics question 4 and README task 7. Touches nothing the earlier layers use |
| `scenario/README.txt` | The scenario README your script should read |
| `scenario/forensics/`, `scenario/extra/` | Four forensics questions |
| `unattend/autounattend.iso` | For building by hand: attach as a second disc for a hands-off Windows 11 install that creates cpadmin and installs VMware Tools. Built from `autounattend.xml` and `cypat/firstlogon.ps1`; rebuild with `build-iso.ps1` after edits |
| `check/check.ps1` | Scorer: prints fixed items per layer and any penalties. `-Baseline` records the seeded state once, so penalties only count mistakes |
| `tests/` | The GitHub check that seeds a throwaway Windows machine, proves each new layer leaves earlier items alone, and solves every item without a penalty |

## Quick start

1. Install VMware Workstation Pro (free for personal use).
2. Download this repo and extract it, for example to your Desktop. Put your `Cypat_windows_script` folder next to it and the VM gets that too.
3. In PowerShell, in this folder:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\build-vm.ps1
   ```

   It finds your Windows 11 ISO in Downloads (or opens Microsoft's download page), then builds everything. The one step you do yourself: when it says **ACTION NEEDED**, turn off Tamper Protection in the VM's Windows Security window. It takes about 1 to 2 hours (`-SkipUpdates` makes it much quicker).
4. For each test: revert to the snapshot `Vulnerable - scenario 1`, run your hardening script, restart, then score it in the VM, in an admin PowerShell window: `powershell -ExecutionPolicy Bypass -File "\\vmware-host\Shared Folders\cypat_windows_vm_image\check\check.ps1"`. (Windows 11 blocks scripts by default, hence `-ExecutionPolicy Bypass`.)

To build it by hand instead, follow [docs/GUIDE.md](docs/GUIDE.md#by-hand).

## Status

Nothing here has been run on a real VM yet, so expect to fix a few things on the first build, such as winget package IDs or the Firefox archive URL. On each push, a GitHub check parses every script with Windows PowerShell 5.1, builds the install disc, and runs all three seed layers, the checker and a full solve on a throwaway Windows Server runner. It cannot run VMware or Windows 11 itself.
