# Answer key: scenario 1

83 scored items: 4 forensics questions, 31 core fixes, 21 state/semifinal fixes, 19 extra fixes and 8 README tasks. `check/check.ps1` tests every row automatically.

## Forensics

| # | Question | Answer |
| --- | --- | --- |
| F1 | Which local user is in Backup Operators? | `jdoe` |
| F2 | What file does the encoded scheduled task write to? | `C:\Windows\Temp\beacon.log` |
| F3 | SHA256 of the program the "Windows Telemetry Helper" service runs | Printed by `seed-advanced.ps1` (a copy of notepad.exe from your build) |
| F4 | What does pressing Shift five times at the sign-in screen open? | `C:\Windows\System32\cmd.exe` |

## Core layer

| # | Issue | Fixed when |
| --- | --- | --- |
| 1 | Unauthorized user hacker123 | Deleted |
| 2 | bsmith in Administrators | Removed |
| 3 | Guest enabled | Disabled (found by SID, so renaming it does not count) |
| 4 | cpadmin blank password | Password changed |
| 5 | jdoe weak password (Password1) | Password changed |
| 6 | bsmith weak password (Summer2024) | Password changed |
| 7 | Min password length 0 | 10 or more |
| 8 | No max password age | 90 days or less |
| 9 | No password history | 5 or more |
| 10 | Complexity off | On |
| 11 | No lockout | Threshold 5 to 10 |
| 12 | Logon auditing off | Success and failure |
| 13 | User Account Management auditing off | Success and failure |
| 14 | UAC off | EnableLUA = 1 |
| 15 | Last user name shown | DontDisplayLastUserName = 1 |
| 16 | Remote Registry automatic and running | Disabled and stopped |
| 17 | SMBv1 on | Removed |
| 18 | Telnet Client on | Removed |
| 19 | TFTP Client on | Removed |
| 20 | IIS installed | Removed |
| 21 | Firewall off | All profiles on (locally or by Group Policy) |
| 22 | Defender real-time off | On |
| 23 | `C:\` excluded from Defender | Exclusion removed |
| 24 | Share `Shared` open to Everyone | Share removed |
| 25 | Wireshark | Uninstalled |
| 26 | Nmap | Uninstalled |
| 27 | .mp3 files in Public Music | Deleted |
| 28 | passwords.txt on Public Desktop | Deleted |
| 29 | WindowsUpdater scheduled task | Removed |
| 30 | `Updater` Run key | Removed |
| 31 | hosts entry for www.microsoft.com | Removed (keep the fileserver.corp.local entry) |

## State and semifinal layer

| # | Issue | Fixed when |
| --- | --- | --- |
| 32 | jdoe in Backup Operators | Removed |
| 33 | jdoe password never expires | Expires |
| 34 | Reversible password encryption | Disabled |
| 35 | Users can debug programs | Administrators only |
| 36 | LM hashes stored | NoLMHash = 1 |
| 37 | LM and NTLMv1 allowed | LmCompatibilityLevel = 5 |
| 38 | Anonymous SAM listing | RestrictAnonymousSAM = 1 |
| 39 | Blank passwords over network | LimitBlankPasswordUse = 1 |
| 40 | WDigest cleartext caching | UseLogonCredential = 0 |
| 41 | Ctrl+Alt+Del not required | DisableCAD = 0 |
| 42 | RDP without NLA | UserAuthentication = 1 (locally or by Group Policy), RDP still on |
| 43 | Windows Update off by policy and service | Policy removed, service not disabled |
| 44 | Defender PUA protection off | On |
| 45 | Defender cloud protection off | On |
| 46 | `C:\ProgramData\SysCache` excluded | Exclusion removed |
| 47 | "Windows Telemetry Helper" service (fake svchost.exe) | Service and file removed |
| 48 | Firewall rule "Windows Update Helper", TCP 4444 | Removed |
| 49 | `\Microsoft\Windows\Maintenance\SysCheck` encoded task | Removed |
| 50 | Hidden .mp4 files in Public Videos\.archive | Deleted |
| 51 | TightVNC | Uninstalled |
| 52 | Outdated Firefox, updates blocked by policy | Updated to the current release |

## Extra layer

Planted by `seed-extra.ps1`, which only touches things no earlier layer or check uses.

| # | Issue | Fixed when |
| --- | --- | --- |
| 60 | Built-in Administrator enabled | Disabled |
| 61 | Hidden administrator `support$` (left out of `net user` lists) | Deleted |
| 62 | Sticky Keys backdoor: `sethc.exe` debugger is cmd.exe | Debugger value removed |
| 63 | `SyncHelper.cmd` in the all-users Startup folder | Deleted |
| 64 | Remote Assistance allowed, with full control | fAllowToGetHelp = 0 (locally or by Group Policy) |
| 65 | AutoPlay on for all drives | NoDriveTypeAutoRun = 255 |
| 66 | SmartScreen turned off by policy | EnableSmartScreen = 1, or the policy removed |
| 67 | UAC elevates administrators without asking | ConsentPromptBehaviorAdmin not 0 |
| 68 | Firewall allows inbound connections by default | Every profile blocks inbound by default (locally or by Group Policy) |
| 69 | SMB server signing not required | RequireSecuritySignature = 1 |
| 70 | Plaintext passwords sent to SMB servers | EnablePlainTextPassword = 0 |
| 71 | Everyone permissions include anonymous users | EveryoneIncludesAnonymous = 0 |
| 72 | Null session access not restricted | RestrictNullSessAccess = 1 |
| 73 | UPnP Device Host automatic and running | Disabled and stopped |
| 74 | SSDP Discovery automatic and running | Disabled and stopped |
| 75 | Routing and Remote Access automatic | Disabled |
| 76 | Simple TCP/IP Services installed | Removed |
| 77 | qBittorrent | Uninstalled |
| 78 | Users may take ownership of files | Administrators only |

## README tasks

| # | Task | Done when |
| --- | --- | --- |
| 53 | Create mlopez | Exists as a standard user |
| 54 | Accounting group | Contains jdoe and mlopez |
| 55 | rkim is listed as an administrator but is a standard user | rkim in Administrators |
| 56 | tlee is on leave | Account disabled (not deleted) |
| 57 | Only Accounting staff may use Remote Desktop | Remote Desktop Users holds only Accounting (or jdoe and mlopez); bsmith removed |
| 58 | Screens lock after 15 minutes | InactivityTimeoutSecs between 1 and 900 |
| 59 | AccountingData share for Accounting only | Share kept, Everyone removed, Accounting allowed |
| 79 | Training share must stay, read-only | Share kept, nobody has more than Read |

## Penalties

Penalties only count mistakes. Run `check.ps1 -Baseline` on the freshly seeded VM before you take the Vulnerable snapshot: it records what is in place, and later runs penalize only something that was in place then and is broken now. A default setting, or anything the seed did not set up, can never cost points. Without a baseline, `check.ps1` counts no penalties and only lists what it sees.

| Mistake | Why |
| --- | --- |
| Deleting cpadmin, rkim, jdoe, bsmith or tlee | All are authorized; tlee must be disabled, not deleted |
| Removing cpadmin from Administrators | You are an authorized administrator |
| Turning Remote Desktop off (locally or by Group Policy), or stopping or disabling TermService | Critical service |
| Stopping or disabling Print Spooler | Critical service |
| Removing Firefox | Required software: update it instead |
| Removing the AccountingData share | README says keep it for Accounting |
| Deleting the hosts entry for fileserver.corp.local | README says keep it |
| Deleting onboarding.mp4 | README says it is required |
| Removing the Training share | README says keep it |
| Setting the lockout threshold to 1 to 4 | Real rounds have penalized it: it can lock users out |
| Locking yourself out of cpadmin | Check by hand |

The baseline also skips any scored item the seed failed to plant (for example, if a winget install failed), so you never get free points. It also records which items existed, so a VM seeded before a layer was added skips that layer's items instead of scoring them: updating this repo never changes an existing VM's score.
