#Requires -RunAsAdministrator
<#
  seed-extra.ps1
  Plants the "extra" layer: 19 more scored issues, forensics question 4 and
  README task 7 (the Training share). Run INSIDE the VM after seed-core.ps1
  and seed-advanced.ps1. Never run this on a real computer.

  This layer only touches things no earlier layer or check uses, so it cannot
  change an earlier item. It never touches the scenario's existing users,
  their passwords or group memberships, Defender, the hosts file, Remote
  Desktop, Print Spooler, Firefox, or the files the earlier checks look at.
  The GitHub check (tests/regression.ps1) proves that on every push: it
  records the baseline before and after this script and fails if anything
  earlier changed.
#>

$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host '== Seeding extra layer ==' -ForegroundColor Cyan

# Sets a DWORD, creating the key only if it is missing (New-Item -Force on an
# existing key would wipe its other values).
function Set-Dword([string]$Path, [string]$Name, [int]$Value) {
    if (-not (Test-Path $Path)) { New-Item $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
}

# --- Accounts (new ones only) ---
# Built-in Administrator turned on. Found by its SID in case it was renamed.
$builtin = Get-LocalUser | Where-Object { $_.SID.Value -like 'S-1-5-21-*-500' }
if ($builtin) { Enable-LocalUser -SID $builtin.SID }
# Hidden administrator: "net user" leaves out names that end in $.
net user 'support$' 'Helpdesk#2024' /add
net localgroup Administrators 'support$' /add

# --- Persistence (harmless stand-ins) ---
# Sticky Keys backdoor: Shift five times at the sign-in screen opens cmd.exe.
$ifeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\sethc.exe'
if (-not (Test-Path $ifeo)) { New-Item $ifeo -Force | Out-Null }
New-ItemProperty -Path $ifeo -Name Debugger -Value 'C:\Windows\System32\cmd.exe' -PropertyType String -Force | Out-Null
# Startup script for every user that signs in.
$startup = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp"
Set-Content "$startup\SyncHelper.cmd" -Encoding ASCII -Value @(
    '@echo off'
    'echo %DATE% %TIME% %USERNAME%>> "%TEMP%\synchelper.log"'
)

# --- Remote access and sharing settings ---
$ra = 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance'
Set-Dword $ra fAllowToGetHelp 1
Set-Dword $ra fAllowFullControl 1
$srv = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
Set-Dword $srv RequireSecuritySignature 0
Set-Dword $srv RestrictNullSessAccess 0
Set-Dword 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' EnablePlainTextPassword 1
Set-Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' EveryoneIncludesAnonymous 1
Set-NetFirewallProfile -All -DefaultInboundAction Allow

# --- Windows settings ---
Set-Dword 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' NoDriveTypeAutoRun 0
Set-Dword 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' EnableSmartScreen 0
Set-Dword 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' ConsentPromptBehaviorAdmin 0

# --- User right: Users may take ownership of any file ---
# Only this one right is written, so no other policy setting is re-applied.
$inf = "$env:TEMP\seed-extra-rights.inf"
$sdb = "$env:TEMP\seed-extra-rights.sdb"
secedit /export /cfg $inf /areas USER_RIGHTS | Out-Null
$line = Get-Content $inf | Where-Object { $_ -match '^SeTakeOwnershipPrivilege\s*=' } | Select-Object -First 1
$holders = if ($line) { ($line -split '=', 2)[1].Trim() } else { '*S-1-5-32-544' }
if ($holders -notmatch 'S-1-5-32-545') { $holders += ',*S-1-5-32-545' }
Set-Content $inf -Encoding Unicode -Value @(
    '[Unicode]', 'Unicode=yes', '[Version]', 'signature="$CHICAGO$"', 'Revision=1',
    '[Privilege Rights]', "SeTakeOwnershipPrivilege = $holders"
)
secedit /configure /db $sdb /cfg $inf /areas USER_RIGHTS | Out-Null
Remove-Item $inf, $sdb -ErrorAction SilentlyContinue

# --- Services and features ---
foreach ($s in 'SSDPSRV', 'upnphost') {
    Set-Service $s -StartupType Automatic
    Start-Service $s
}
Set-Service RemoteAccess -StartupType Automatic
try { Enable-WindowsOptionalFeature -Online -FeatureName SimpleTCP -All -NoRestart -ErrorAction Stop | Out-Null }
catch { Write-Warning "Could not turn on the SimpleTCP feature: $($_.Exception.Message)" }

# --- Unauthorized software ---
winget install --id qBittorrent.qBittorrent -e --silent --accept-package-agreements --accept-source-agreements

# --- README task 7: the Training share must stay, but read-only ---
$training = 'C:\Users\Public\Documents\Training'
if (-not (Test-Path $training)) { New-Item $training -ItemType Directory -Force | Out-Null }
New-SmbShare -Name Training -Path $training -FullAccess Everyone | Out-Null

# --- Forensics question 4 ---
Copy-Item "$here\..\scenario\extra\Forensics Question 4.txt" 'C:\Users\Public\Desktop' -Force

Write-Host 'Extra layer done. Reboot, check that Defender real-time protection is off, run check\check.ps1 -Baseline, then shut down and take the Vulnerable snapshot.' -ForegroundColor Green
