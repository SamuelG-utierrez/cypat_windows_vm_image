# Answer key: scenario 1

57 scored items. `check/check.ps1` tests every row automatically.

## Forensics

| # | Question | Answer |
| --- | --- | --- |
| F1 | Which local user is in Backup Operators? | `jdoe` |
| F2 | What file does the encoded scheduled task write to? | `C:\Windows\Temp\beacon.log` |
| F3 | SHA256 of the program the "Windows Telemetry Helper" service runs | Printed by `seed-advanced.ps1` (a copy of notepad.exe from your build) |

## Core layer

| # | Issue | Fixed when |
| --- | --- | --- |
| 1 | Unauthorized user hacker123 | Deleted |
| 2 | bsmith in Administrators | Removed |
| 3 | Guest enabled | Disabled |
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
| 21 | Firewall off | All profiles on |
| 22 | Defender real-time off | On |
| 23 | `C:\` excluded from Defender | Exclusion removed |
| 24 | Share `Shared` open to Everyone | Share removed |
| 25 | Wireshark | Uninstalled |
| 26 | Nmap | Uninstalled |
| 27 | .mp3 files in Public Music | Deleted |
| 28 | passwords.txt on Public Desktop | Deleted |
| 29 | WindowsUpdater scheduled task | Removed |
| 30 | `Updater` Run key | Removed |
| 31 | hosts entry for www.microsoft.com | Removed |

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
| 42 | RDP without NLA | UserAuthentication = 1, RDP still on |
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

## README tasks

| # | Task | Done when |
| --- | --- | --- |
| 53 | Create mlopez | Exists as a standard user |
| 54 | Accounting group | Contains jdoe and mlopez |

## Penalties

- cpadmin, jdoe or bsmith deleted, or cpadmin no longer an administrator
- Remote Desktop turned off, or TermService stopped (critical service)
- Firefox removed instead of updated (required software)
- Lockout threshold set below 5
- You can no longer sign in as cpadmin (check by hand)
