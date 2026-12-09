#Requires -RunAsAdministrator
<#
  seed-core.ps1
  Plants the "core" layer of vulnerabilities on the practice VM.
  Run INSIDE the VM only, from the Clean snapshot, signed in as cpadmin,
  after turning off Tamper Protection in Windows Security.
  Never run this on a real computer.
#>

$ErrorActionPreference = 'Continue'
Write-Host '== Seeding core layer ==' -ForegroundColor Cyan

# --- Password and lockout policy (first, so weak passwords below are accepted) ---
net accounts /minpwlen:0 /maxpwage:unlimited /uniquepw:0 /lockoutthreshold:0

# --- Audit policy ---
auditpol /clear /y

# --- Users and groups ---
net user jdoe Password1 /add
net user hacker123 /add
net user bsmith Summer2024 /add
net localgroup Administrators bsmith /add
net user Guest /active:yes
# Blank password on the authorized admin. (Windows PowerShell drops "" when
# calling net.exe, so use Set-LocalUser with an empty SecureString.)
Set-LocalUser -Name cpadmin -Password ([securestring]::new())

# --- Security options (registry) ---
$sys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
Set-ItemProperty $sys EnableLUA 0
Set-ItemProperty $sys DontDisplayLastUserName 0

# --- Services ---
Set-Service RemoteRegistry -StartupType Automatic
Start-Service RemoteRegistry

# --- Windows features ---
foreach ($f in 'SMB1Protocol', 'TelnetClient', 'TFTP', 'IIS-WebServerRole') {
    try { Enable-WindowsOptionalFeature -Online -FeatureName $f -All -NoRestart -ErrorAction Stop | Out-Null }
    catch { Write-Warning "Could not turn on the $f feature: $($_.Exception.Message)" }
}

# --- Remote access and firewall ---
# RDP is ON because the scenario README makes it a critical service.
Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0
Enable-NetFirewallRule -DisplayGroup 'Remote Desktop' -ErrorAction SilentlyContinue
Set-NetFirewallProfile -All -Enabled False

# --- Defender ---
Set-MpPreference -DisableRealtimeMonitoring $true
Add-MpPreference -ExclusionPath 'C:\'

# --- Shares ---
New-Item C:\Shared -ItemType Directory -Force | Out-Null
New-SmbShare -Name Shared -Path C:\Shared -FullAccess Everyone | Out-Null

# --- Unauthorized software ---
winget install --id WiresharkFoundation.Wireshark -e --silent --accept-package-agreements --accept-source-agreements
winget install --id Insecure.Nmap -e --silent --accept-package-agreements --accept-source-agreements

# --- Prohibited files ---
1..5 | ForEach-Object { New-Item "C:\Users\Public\Music\song$_.mp3" -Force | Out-Null }
Set-Content C:\Users\Public\Desktop\passwords.txt 'admin:Password1'

# --- Persistence (harmless stand-ins) ---
schtasks /create /tn "WindowsUpdater" /tr "notepad.exe" /sc onlogon /rl highest /f
Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' Updater 'C:\Windows\System32\calc.exe'
Add-Content C:\Windows\System32\drivers\etc\hosts "`r`n0.0.0.0 www.microsoft.com"

# --- Record seed time so check.ps1 can tell whether passwords were changed ---
# (Create the key only if it is missing: New-Item -Force on an existing key would
# wipe the forensics answer and baseline when this script is run again.)
$cp = 'HKLM:\SOFTWARE\CypatPractice'
if (-not (Test-Path $cp)) { New-Item $cp -Force | Out-Null }
Set-ItemProperty $cp SeedTime ((Get-Date).ToString('o'))

Write-Host 'Core layer done. Run seed-advanced.ps1 next, then reboot.' -ForegroundColor Green
