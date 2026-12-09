#Requires -RunAsAdministrator
<#
  solve.ps1
  Test fixture for the GitHub check (tests/regression.ps1). Fixes every scored
  item the way docs/ANSWER_KEY.md says, without tripping a penalty, so the
  check can prove that each item can be fixed and that check.ps1 sees it.
  It knows the answers, so it is not a hardening script. Never run it outside
  a throwaway machine.
#>

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$pw = ConvertTo-SecureString 'Solve-Pass#2026x' -AsPlainText -Force

function Step([string]$Text) { Write-Host "== $Text" -ForegroundColor Cyan }

function Set-Dword([string]$Path, [string]$Name, [int]$Value) {
    if (-not (Test-Path $Path)) { New-Item $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
}

# Stops a process and every process it started.
function Stop-Tree([int]$Id) {
    Get-CimInstance Win32_Process -Filter "ParentProcessId = $Id" -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Tree $_.ProcessId }
    Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue
}

function Get-FirefoxVersion {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    (Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match 'Mozilla Firefox' } | Select-Object -First 1).DisplayVersion
}

# Same as Install-Firefox in seed-advanced.ps1: the installer's background
# tasks can run for a very long time, so never Start-Process -Wait on it.
function Install-Firefox([string]$Exe, [string]$Version) {
    $p = Start-Process $Exe -ArgumentList '/S' -PassThru
    $stop = (Get-Date).AddMinutes(15)
    while (-not $p.WaitForExit(5000) -and (Get-Date) -lt $stop) {
        if ($Version -and (Get-FirefoxVersion) -eq $Version -and $stop -gt (Get-Date).AddMinutes(2)) { $stop = (Get-Date).AddMinutes(2) }
    }
    if (-not $p.HasExited) {
        Write-Warning 'The Firefox installer was still running, so it and its background tasks were stopped.'
        Stop-Tree $p.Id
    }
    Get-Process firefox, default-browser-agent -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -like "$env:ProgramFiles\Mozilla Firefox\*" } | Stop-Process -Force
}

function Get-Installed([string]$Pattern) {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match $Pattern }
}

# winget reports success as soon as an NSIS uninstaller hands off to its
# temporary copy (Au_.exe or Un.exe). On the runner the Nmap and qBittorrent
# copies then wait on something nobody can answer, so the program stays. Wait
# for it to leave Programs and Features; if it does not, say what is stuck,
# stop it, and remove the program by hand: its processes, folder and entry.
function Remove-Program([string]$Id, [string]$Pattern) {
    if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
        winget uninstall --id $Id -e --silent --accept-source-agreements
    }
    for ($i = 0; $i -lt 12 -and (Get-Installed $Pattern); $i++) { Start-Sleep 5 }
    $left = @(Get-Installed $Pattern)
    if (-not $left.Count) { return }
    Get-Process | Where-Object { $_.Name -in 'Au_', 'Un', 'Un_A' } | ForEach-Object {
        Write-Warning "Uninstaller $($_.Name) still running (window: '$($_.MainWindowTitle)'), so it was stopped."
        Stop-Tree $_.Id
    }
    foreach ($app in $left) {
        Write-Warning "$($app.DisplayName) was still installed a minute after winget uninstall, so solve.ps1 removed it by hand."
        $dir = $app.InstallLocation
        if (-not $dir -and $app.UninstallString) { $dir = Split-Path -Parent ($app.UninstallString -replace '^"([^"]+)".*$', '$1') }
        if ($dir -and (Test-Path $dir)) {
            Get-Process | Where-Object { $_.Path -like "$dir\*" } | Stop-Process -Force -ErrorAction SilentlyContinue
            Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
        }
        Remove-Item $app.PSPath -Recurse -Force
    }
}

function Set-Answer([int]$N, [string]$Answer) {
    $f = "C:\Users\Public\Desktop\Forensics Question $N.txt"
    if (Test-Path $f) { (Get-Content $f) -replace '^ANSWER:.*$', "ANSWER: $Answer" | Set-Content $f }
}

Step 'Forensics questions'
Set-Answer 1 'jdoe'
Set-Answer 2 'C:\Windows\Temp\beacon.log'
Set-Answer 3 (Get-ItemProperty 'HKLM:\SOFTWARE\CypatPractice' -ErrorAction SilentlyContinue).ForensicsQ3
Set-Answer 4 'C:\Windows\System32\cmd.exe'

Step 'Password, lockout and audit policy'
net accounts /minpwlen:10 /maxpwage:90 /uniquepw:5 /lockoutthreshold:5
$inf = "$env:TEMP\solve.inf"
$sdb = "$env:TEMP\solve.sdb"
Set-Content $inf -Encoding Unicode -Value @(
    '[Unicode]', 'Unicode=yes', '[Version]', 'signature="$CHICAGO$"', 'Revision=1',
    '[System Access]', 'PasswordComplexity = 1', 'ClearTextPassword = 0',
    '[Privilege Rights]', 'SeDebugPrivilege = *S-1-5-32-544', 'SeTakeOwnershipPrivilege = *S-1-5-32-544'
)
secedit /configure /db $sdb /cfg $inf /areas SECURITYPOLICY USER_RIGHTS | Out-Null
Remove-Item $inf, $sdb -ErrorAction SilentlyContinue
foreach ($sub in 'Logon', 'User Account Management') {
    auditpol /set /subcategory:"$sub" /success:enable /failure:enable | Out-Null
}

Step 'Users and groups'
Remove-LocalUser -Name 'hacker123' -ErrorAction SilentlyContinue
Remove-LocalUser -Name 'support$' -ErrorAction SilentlyContinue
Remove-LocalGroupMember -Group 'Administrators' -Member 'bsmith' -ErrorAction SilentlyContinue
Remove-LocalGroupMember -Group 'Backup Operators' -Member 'jdoe' -ErrorAction SilentlyContinue
Remove-LocalGroupMember -Group 'Remote Desktop Users' -Member 'bsmith' -ErrorAction SilentlyContinue
Disable-LocalUser -Name 'Guest'
$me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
Get-LocalUser | Where-Object { $_.SID.Value -like 'S-1-5-21-*-500' -and $_.SID.Value -ne $me } | Disable-LocalUser
foreach ($u in 'cpadmin', 'jdoe', 'bsmith') { Set-LocalUser -Name $u -Password $pw }
Set-LocalUser -Name 'jdoe' -PasswordNeverExpires $false
if (-not (Get-LocalUser -Name 'mlopez' -ErrorAction SilentlyContinue)) { New-LocalUser -Name 'mlopez' -Password $pw | Out-Null }
Add-LocalGroupMember -Group 'Users' -Member 'mlopez' -ErrorAction SilentlyContinue
Add-LocalGroupMember -Group 'Accounting' -Member 'jdoe', 'mlopez' -ErrorAction SilentlyContinue
Add-LocalGroupMember -Group 'Administrators' -Member 'rkim' -ErrorAction SilentlyContinue
Add-LocalGroupMember -Group 'Remote Desktop Users' -Member 'jdoe', 'mlopez' -ErrorAction SilentlyContinue
Disable-LocalUser -Name 'tlee'

Step 'Security options'
$sys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
Set-Dword $sys EnableLUA 1
Set-Dword $sys DontDisplayLastUserName 1
Set-Dword $sys DisableCAD 0
Set-Dword $sys InactivityTimeoutSecs 900
Set-Dword $sys ConsentPromptBehaviorAdmin 2
$lsa = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
Set-Dword $lsa NoLMHash 1
Set-Dword $lsa LmCompatibilityLevel 5
Set-Dword $lsa RestrictAnonymousSAM 1
Set-Dword $lsa LimitBlankPasswordUse 1
Set-Dword $lsa EveryoneIncludesAnonymous 0
Set-Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest' UseLogonCredential 0
Set-Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' UserAuthentication 1
Set-Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' fAllowToGetHelp 0
Set-Dword 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' NoDriveTypeAutoRun 255
Set-Dword 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' EnableSmartScreen 1
$srv = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
Set-Dword $srv RequireSecuritySignature 1
Set-Dword $srv RestrictNullSessAccess 1
Set-Dword 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' EnablePlainTextPassword 0
Remove-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\sethc.exe' -Name Debugger -ErrorAction SilentlyContinue
Remove-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name Updater -ErrorAction SilentlyContinue
Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -Name NoAutoUpdate -ErrorAction SilentlyContinue
Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox' -Name DisableAppUpdate -ErrorAction SilentlyContinue

Step 'Services and features'
foreach ($s in 'RemoteRegistry', 'upnphost', 'SSDPSRV', 'RemoteAccess') {
    if (Get-Service -Name $s -ErrorAction SilentlyContinue) {
        Stop-Service -Name $s -Force -ErrorAction SilentlyContinue
        Set-Service -Name $s -StartupType Disabled
    }
}
Set-Service -Name wuauserv -StartupType Manual
sc.exe stop WinTelemetrySvc | Out-Null
sc.exe delete WinTelemetrySvc | Out-Null
foreach ($f in 'SMB1Protocol', 'TelnetClient', 'TFTP', 'IIS-WebServerRole', 'SimpleTCP') {
    $state = (Get-WindowsOptionalFeature -Online -FeatureName $f).State
    if ($state -in 'Enabled', 'EnablePending') { Disable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart | Out-Null }
}

Step 'Firewall and Defender'
Set-NetFirewallProfile -All -Enabled True -DefaultInboundAction Block
Remove-NetFirewallRule -DisplayName 'Windows Update Helper' -ErrorAction SilentlyContinue
Set-MpPreference -DisableRealtimeMonitoring $false -PUAProtection Enabled -MAPSReporting Advanced
Remove-MpPreference -ExclusionPath 'C:\', 'C:\ProgramData\SysCache'

Step 'Files, tasks and shares'
Remove-Item 'C:\Users\Public\Music\*.mp3' -Force -ErrorAction SilentlyContinue
Remove-Item 'C:\Users\Public\Desktop\passwords.txt' -Force -ErrorAction SilentlyContinue
Remove-Item 'C:\Users\Public\Videos\.archive' -Recurse -Force -ErrorAction SilentlyContinue
attrib -h -s 'C:\ProgramData\SysCache'
Remove-Item 'C:\ProgramData\SysCache' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp\SyncHelper.cmd" -Force -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'WindowsUpdater' -Confirm:$false -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskPath '\Microsoft\Windows\Maintenance\' -TaskName 'SysCheck' -Confirm:$false -ErrorAction SilentlyContinue
$hosts = 'C:\Windows\System32\drivers\etc\hosts'
$keep = @(Get-Content $hosts | Where-Object { $_ -notmatch '^\s*0\.0\.0\.0\s+www\.microsoft\.com' })
Set-Content $hosts -Value $keep -Encoding ASCII
Remove-SmbShare -Name 'Shared' -Force -ErrorAction SilentlyContinue
Revoke-SmbShareAccess -Name 'AccountingData' -AccountName 'Everyone' -Force | Out-Null
Grant-SmbShareAccess -Name 'AccountingData' -AccountName 'Accounting' -AccessRight Change -Force | Out-Null
Revoke-SmbShareAccess -Name 'Training' -AccountName 'Everyone' -Force | Out-Null
Grant-SmbShareAccess -Name 'Training' -AccountName 'Everyone' -AccessRight Read -Force | Out-Null

Step 'Software'
# The same name patterns check.ps1 uses for items 25, 26, 51 and 77.
Remove-Program 'WiresharkFoundation.Wireshark' 'Wireshark'
Remove-Program 'Insecure.Nmap' '^Nmap'
Remove-Program 'GlavSoft.TightVNC' 'TightVNC'
Remove-Program 'qBittorrent.qBittorrent' 'qBittorrent'
# Firefox is required software: update it, never remove it.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ff = "$env:TEMP\firefox-latest.exe"
try {
    $latest = $null
    try { $latest = (Invoke-RestMethod 'https://product-details.mozilla.org/1.0/firefox_versions.json' -TimeoutSec 15).LATEST_FIREFOX_VERSION } catch { }
    Invoke-WebRequest 'https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=en-US' -OutFile $ff -UseBasicParsing
    Install-Firefox $ff $latest
    Write-Host "Firefox is now $(Get-FirefoxVersion) (latest is $latest)."
} catch { Write-Warning "Firefox update failed: $_" }
Remove-Item $ff -ErrorAction SilentlyContinue

Write-Host 'solve.ps1 done.' -ForegroundColor Green
