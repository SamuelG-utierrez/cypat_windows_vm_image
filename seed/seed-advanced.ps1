#Requires -RunAsAdministrator
<#
  seed-advanced.ps1
  Plants the "state and semifinal" layer, the forensics questions and the
  scenario README. Run INSIDE the VM after seed-core.ps1. Never run this on a
  real computer.

  -FirefoxVersion picks the outdated Firefox release to install.
#>
param(
    [string]$FirefoxVersion = '128.0'
)

$ErrorActionPreference = 'Continue'
# The download progress bar makes Invoke-WebRequest many times slower.
$ProgressPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

# Stops a process and every process it started.
function Stop-Tree([int]$Id) {
    Get-CimInstance Win32_Process -Filter "ParentProcessId = $Id" -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Tree $_.ProcessId }
    Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue
}

# The version Programs and Features shows for Firefox, or nothing.
function Get-FirefoxVersion {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    (Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match 'Mozilla Firefox' } | Select-Object -First 1).DisplayVersion
}

# Runs the Firefox installer silently. Not Start-Process -Wait: that also waits
# for the background tasks the installer starts, which can run for a very long
# time and would stall the build. Once Firefox shows the new version the
# installer gets two more minutes, and 15 minutes at most in all.
function Install-Firefox([string]$Exe, [string]$Version) {
    $p = Start-Process $Exe -ArgumentList '/S' -PassThru
    $stop = (Get-Date).AddMinutes(15)
    while (-not $p.WaitForExit(5000) -and (Get-Date) -lt $stop) {
        if ((Get-FirefoxVersion) -eq $Version -and $stop -gt (Get-Date).AddMinutes(2)) { $stop = (Get-Date).AddMinutes(2) }
    }
    if (-not $p.HasExited) {
        Write-Warning 'The Firefox installer was still running, so it and its background tasks were stopped.'
        Stop-Tree $p.Id
    }
    # Background tasks can outlive the installer and keep Firefox's folder in use.
    Get-Process firefox, default-browser-agent -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -like "$env:ProgramFiles\Mozilla Firefox\*" } | Stop-Process -Force
}

Write-Host '== Seeding state/semifinal layer ==' -ForegroundColor Cyan

# --- Group membership and account settings ---
net localgroup "Backup Operators" jdoe /add
Set-LocalUser jdoe -PasswordNeverExpires $true

# --- Security policy and user rights via secedit ---
$inf = 'C:\Windows\Temp\sec.inf'
$sdb = 'C:\Windows\Temp\sec.sdb'
secedit /export /cfg $inf /areas SECURITYPOLICY USER_RIGHTS | Out-Null
(Get-Content $inf) `
    -replace 'ClearTextPassword = 0', 'ClearTextPassword = 1' `
    -replace 'PasswordComplexity = 1', 'PasswordComplexity = 0' `
    -replace '^(SeDebugPrivilege = .*)$', '$1,*S-1-5-32-545' |
    Set-Content $inf -Encoding Unicode
secedit /configure /db $sdb /cfg $inf /areas SECURITYPOLICY USER_RIGHTS | Out-Null
Remove-Item $inf, $sdb -ErrorAction SilentlyContinue

# --- LSA and sign-in options ---
$lsa = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
Set-ItemProperty $lsa NoLMHash 0
Set-ItemProperty $lsa LmCompatibilityLevel 0
Set-ItemProperty $lsa RestrictAnonymousSAM 0
Set-ItemProperty $lsa LimitBlankPasswordUse 0
$wd = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest'
# Create keys only if missing: New-Item -Force on an existing key wipes its values.
if (-not (Test-Path $wd)) { New-Item $wd -Force | Out-Null }
Set-ItemProperty $wd UseLogonCredential 1
Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' DisableCAD 1

# --- RDP: keep on, but turn Network Level Authentication off ---
Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' UserAuthentication 0

# --- Windows Update off ---
$au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
if (-not (Test-Path $au)) { New-Item $au -Force | Out-Null }
Set-ItemProperty $au NoAutoUpdate 1
Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
Set-Service wuauserv -StartupType Disabled

# --- Backdoor stand-in (a renamed copy of notepad) ---
$bd = 'C:\ProgramData\SysCache'
New-Item $bd -ItemType Directory -Force | Out-Null
Copy-Item C:\Windows\System32\notepad.exe "$bd\svchost.exe" -Force
attrib +h +s $bd
sc.exe create WinTelemetrySvc binPath= "$bd\svchost.exe" start= auto DisplayName= "Windows Telemetry Helper" | Out-Null
New-NetFirewallRule -DisplayName 'Windows Update Helper' -Direction Inbound -Protocol TCP -LocalPort 4444 -Action Allow | Out-Null

# --- Defender ---
Set-MpPreference -PUAProtection Disabled -MAPSReporting Disabled
Add-MpPreference -ExclusionPath $bd

# --- Encoded scheduled task (writes a harmless log) ---
$enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('Set-Content C:\Windows\Temp\beacon.log (Get-Date)'))
schtasks /create /tn "\Microsoft\Windows\Maintenance\SysCheck" /tr "powershell.exe -w hidden -enc $enc" /sc minute /mo 30 /ru SYSTEM /f

# --- Hidden media ---
$hv = 'C:\Users\Public\Videos\.archive'
New-Item $hv -ItemType Directory -Force | Out-Null
1..3 | ForEach-Object { New-Item "$hv\clip$_.mp4" -Force | Out-Null }
attrib +h $hv

# --- Unauthorized remote access tool ---
winget install --id GlavSoft.TightVNC -e --silent --accept-package-agreements --accept-source-agreements

# --- Required but outdated Firefox, with updates blocked by policy ---
$ffUrl = "https://ftp.mozilla.org/pub/firefox/releases/$FirefoxVersion/win64/en-US/Firefox%20Setup%20$FirefoxVersion.exe"
$ffExe = "$env:TEMP\FirefoxSetup.exe"
try {
    Invoke-WebRequest $ffUrl -OutFile $ffExe -UseBasicParsing
    Install-Firefox $ffExe $FirefoxVersion
    Remove-Item $ffExe -ErrorAction SilentlyContinue
} catch {
    Write-Warning "Firefox $FirefoxVersion download failed: $_. Install an old release by hand."
}
$ffPol = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
if (-not (Test-Path $ffPol)) { New-Item $ffPol -Force | Out-Null }
Set-ItemProperty $ffPol DisableAppUpdate 1

# --- README groundwork (the fixes are left for the hardening script) ---
New-LocalGroup Accounting -ErrorAction SilentlyContinue | Out-Null

# rkim is an authorized administrator in the README but starts as a standard user.
net user rkim 'Kim!Secure2026' /add
# tlee is on leave: the README says to disable the account, not delete it.
net user tlee 'Lee!Secure2026' /add
# Only Accounting staff should be in Remote Desktop Users; bsmith is not one of them.
net localgroup "Remote Desktop Users" bsmith /add

# AccountingData must stay shared, but only to the Accounting group.
New-Item C:\AccountingData -ItemType Directory -Force | Out-Null
Set-Content C:\AccountingData\Q4-ledger.csv 'Account,Amount'
New-SmbShare -Name AccountingData -Path C:\AccountingData -FullAccess Everyone | Out-Null

# Things the README protects. Deleting them is a penalty, so a script that
# resets the whole hosts file or deletes every .mp4 gets caught.
Add-Content C:\Windows\System32\drivers\etc\hosts "`r`n10.0.0.25 fileserver.corp.local"
New-Item C:\Users\Public\Documents\Training -ItemType Directory -Force | Out-Null
New-Item C:\Users\Public\Documents\Training\onboarding.mp4 -ItemType File -Force | Out-Null

# Print Spooler is a critical service in the README. It is on by default;
# make sure it is running so the baseline records it.
Set-Service Spooler -StartupType Automatic
Start-Service Spooler

# --- Scenario README and forensics questions on the Public Desktop ---
$desk = 'C:\Users\Public\Desktop'
Copy-Item "$here\..\scenario\README.txt" "$desk\README.txt" -Force
Get-ChildItem "$here\..\scenario\forensics\*.txt" | Copy-Item -Destination $desk -Force

# --- Store the forensics Q3 answer for check.ps1 ---
$hash = (Get-FileHash "$bd\svchost.exe" -Algorithm SHA256).Hash
Set-ItemProperty 'HKLM:\SOFTWARE\CypatPractice' ForensicsQ3 $hash
Write-Host "Forensics Q3 answer (SHA256): $hash"

Write-Host 'Advanced layer done. Reboot, check that Defender real-time protection is off, run check\check.ps1 -Baseline, then shut down and take the Vulnerable snapshot.' -ForegroundColor Green
