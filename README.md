# CyberPatriot Windows practice VM

Scripts to turn a clean Windows 11 VM in VMware Workstation into a CyberPatriot-style practice image, at roughly state-round difficulty leaning toward semifinals, plus a checker that scores your hardening script against it.

> **Only run the seed scripts inside a disposable VM.** They deliberately weaken Windows: blank passwords, firewall off, Defender off, open shares, a fake backdoor service. Everything they plant is a harmless stand-in, but never run them on a real computer.

## Layout

| Path | What it is |
| --- | --- |
| [docs/GUIDE.md](docs/GUIDE.md) | Step-by-step: build the VM, snapshot, seed, test loop |
| [docs/ANSWER_KEY.md](docs/ANSWER_KEY.md) | All 62 scored items and the penalties |
| `seed/seed-core.ps1` | Core layer: users, policies, services, features, firewall, Defender, shares, software, files, persistence |
| `seed/seed-advanced.ps1` | State/semifinal layer: user rights, LSA and RDP options, disguised backdoor, encoded task, hidden files, outdated required Firefox; also places the README and forensics questions |
| `scenario/README.txt` | The scenario README your script should read |
| `scenario/forensics/` | Three forensics questions |
| `unattend/autounattend.iso` | Attach as a second disc for a hands-off Windows 11 install that creates cpadmin and installs VMware Tools. Built from `autounattend.xml` and `cypat/firstlogon.ps1`; rebuild with `build-iso.ps1` after edits |
| `check/check.ps1` | Scorer: prints fixed items per layer and any penalties. `-Baseline` records the seeded state once, so penalties only count mistakes |

## Quick start

1. Build a Windows 11 Pro VM (attach `unattend/autounattend.iso` for an automatic install) and take a `Clean` snapshot ([guide](docs/GUIDE.md)).
2. Inside the VM, as admin: run `seed\seed-core.ps1`, then `seed\seed-advanced.ps1`, and reboot.
3. Run `check\check.ps1 -Baseline`, shut down, and snapshot as `Vulnerable - scenario 1`.
4. For each test: revert, run your hardening script, reboot, run `check\check.ps1`.

## Status

The scripts have not yet been run on a real VM. Expect to fix a few things on the first build, such as winget package IDs or the Firefox archive URL.
