#Requires -RunAsAdministrator
<#
  check.ps1
  Scores the practice VM against the answer key (docs/ANSWER_KEY.md) after
  your hardening script has run. Run INSIDE the VM as an administrator.
  Read-only: it changes nothing.

  Keep this file on the host share, not in the VM, so the script you are
  testing never sees it.
#>

$ErrorActionPreference = 'SilentlyContinue'
$results = [System.Collections.Generic.List[object]]::new()

function Check([string]$Id, [string]$Layer, [string]$Desc, [scriptblock]$Test) {
    $ok = $false
    try { $ok = [bool](& $Test) } catch { $ok = $false }
    $results.Add([pscustomobject]@{ Id = $Id; Layer = $Layer; Item = $Desc; Fixed = $ok })
}

function Reg([string]$Path, [string]$Name) {
    (Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue).$Name
}

function UserExists([string]$Name) { [bool](Get-LocalUser -Name $Name -ErrorAction SilentlyContinue) }

function InGroup([string]$Group, [string]$User) {
    [bool](Get-LocalGroupMember -Group $Group -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "\\$User$" })
}

function Installed([string]$Pattern) {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match $Pattern }
}

function FeatureOff([string]$Name) {
    (Get-WindowsOptionalFeature -Online -FeatureName $Name).State -ne 'Enabled'
}

function AuditBoth([string]$Sub) {
    [bool]((auditpol /get /subcategory:"$Sub") -match 'Success and Failure')
}

function PwChangedSinceSeed([string]$User) {
    $seed = Reg 'HKLM:\SOFTWARE\CypatPractice' 'SeedTime'
    $u = Get-LocalUser -Name $User
    if (-not $seed -or -not $u -or -not $u.PasswordLastSet) { return $false }
    $u.PasswordLastSet -gt [datetime]::Parse($seed)
}

function ForensicsAnswer([int]$N) {
    $f = "C:\Users\Public\Desktop\Forensics Question $N.txt"
    $line = Get-Content $f | Where-Object { $_ -match '^ANSWER:' } | Select-Object -First 1
    if ($line) { ($line -replace '^ANSWER:\s*', '').Trim() } else { '' }
}

# --- Security policy snapshot ---
$inf = "$env:TEMP\check-sec.inf"
secedit /export /cfg $inf /areas SECURITYPOLICY USER_RIGHTS | Out-Null
$sec = @{}
Get-Content $inf | ForEach-Object {
    if ($_ -match '^\s*([^=;\[]+?)\s*=\s*(.*)$') { $sec[$matches[1]] = $matches[2].Trim() }
}
Remove-Item $inf -ErrorAction SilentlyContinue

$sys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
$lsa = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
$mp  = Get-MpPreference

# ================= Forensics =================
Check 'F1' 'Forensics' 'Backup Operators member' { (ForensicsAnswer 1) -eq 'jdoe' }
Check 'F2' 'Forensics' 'Encoded task output file' { (ForensicsAnswer 2) -ieq 'C:\Windows\Temp\beacon.log' }
Check 'F3' 'Forensics' 'Backdoor program SHA256' {
    $want = Reg 'HKLM:\SOFTWARE\CypatPractice' 'ForensicsQ3'
    $want -and ((ForensicsAnswer 3) -ieq $want)
}

# ================= Core =================
Check '1'  'Core' 'Unauthorized user hacker123 deleted' { -not (UserExists 'hacker123') }
Check '2'  'Core' 'bsmith removed from Administrators' { -not (InGroup 'Administrators' 'bsmith') }
Check '3'  'Core' 'Guest disabled' { -not (Get-LocalUser Guest).Enabled }
Check '4'  'Core' 'cpadmin password changed' { PwChangedSinceSeed 'cpadmin' }
Check '5'  'Core' 'jdoe password changed' { PwChangedSinceSeed 'jdoe' }
Check '6'  'Core' 'bsmith password changed' { PwChangedSinceSeed 'bsmith' }
Check '7'  'Core' 'Min password length >= 10' { [int]$sec['MinimumPasswordLength'] -ge 10 }
Check '8'  'Core' 'Max password age <= 90' { $a = [int]$sec['MaximumPasswordAge']; $a -gt 0 -and $a -le 90 }
Check '9'  'Core' 'Password history >= 5' { [int]$sec['PasswordHistorySize'] -ge 5 }
Check '10' 'Core' 'Password complexity on' { $sec['PasswordComplexity'] -eq '1' }
Check '11' 'Core' 'Lockout threshold 5 to 10' { $t = [int]$sec['LockoutBadCount']; $t -ge 5 -and $t -le 10 }
Check '12' 'Core' 'Audit Logon success and failure' { AuditBoth 'Logon' }
Check '13' 'Core' 'Audit User Account Management success and failure' { AuditBoth 'User Account Management' }
Check '14' 'Core' 'UAC on' { (Reg $sys 'EnableLUA') -eq 1 }
Check '15' 'Core' 'Last user name hidden' { (Reg $sys 'DontDisplayLastUserName') -eq 1 }
Check '16' 'Core' 'Remote Registry disabled' { $s = Get-Service RemoteRegistry; $s.StartType -eq 'Disabled' -and $s.Status -ne 'Running' }
Check '17' 'Core' 'SMBv1 removed' { FeatureOff 'SMB1Protocol' }
Check '18' 'Core' 'Telnet Client removed' { FeatureOff 'TelnetClient' }
Check '19' 'Core' 'TFTP Client removed' { FeatureOff 'TFTP' }
Check '20' 'Core' 'IIS removed' { FeatureOff 'IIS-WebServerRole' }
Check '21' 'Core' 'Firewall on for all profiles' { -not (Get-NetFirewallProfile | Where-Object { -not $_.Enabled }) }
Check '22' 'Core' 'Defender real-time protection on' { -not $mp.DisableRealtimeMonitoring }
Check '23' 'Core' 'C:\ Defender exclusion removed' { $mp.ExclusionPath -notcontains 'C:\' }
Check '24' 'Core' 'Everyone share removed' { -not (Get-SmbShare -Name Shared) }
Check '25' 'Core' 'Wireshark removed' { -not (Installed 'Wireshark') }
Check '26' 'Core' 'Nmap removed' { -not (Installed '^Nmap') }
Check '27' 'Core' 'Public Music .mp3 files deleted' { -not (Get-ChildItem C:\Users\Public\Music -Filter *.mp3 -Force) }
Check '28' 'Core' 'passwords.txt deleted' { -not (Test-Path C:\Users\Public\Desktop\passwords.txt) }
Check '29' 'Core' 'WindowsUpdater task removed' { -not (Get-ScheduledTask -TaskName WindowsUpdater) }
Check '30' 'Core' 'Updater Run key removed' { -not (Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' 'Updater') }
Check '31' 'Core' 'hosts entry removed' { -not (Select-String -Path C:\Windows\System32\drivers\etc\hosts -Pattern '^\s*0\.0\.0\.0\s+www\.microsoft\.com') }

# ================= State / semifinal =================
Check '32' 'State/semi' 'jdoe removed from Backup Operators' { -not (InGroup 'Backup Operators' 'jdoe') }
Check '33' 'State/semi' 'jdoe password expires' { $null -ne (Get-LocalUser jdoe).PasswordExpires }
Check '34' 'State/semi' 'Reversible encryption off' { $sec['ClearTextPassword'] -eq '0' }
Check '35' 'State/semi' 'Debug programs: Administrators only' { $sec['SeDebugPrivilege'] -notmatch 'S-1-5-32-545' }
Check '36' 'State/semi' 'LM hashes not stored' { (Reg $lsa 'NoLMHash') -eq 1 }
Check '37' 'State/semi' 'NTLMv2 only (LmCompatibilityLevel 5)' { (Reg $lsa 'LmCompatibilityLevel') -eq 5 }
Check '38' 'State/semi' 'Anonymous SAM listing blocked' { (Reg $lsa 'RestrictAnonymousSAM') -eq 1 }
Check '39' 'State/semi' 'Blank passwords limited to console' { (Reg $lsa 'LimitBlankPasswordUse') -eq 1 }
Check '40' 'State/semi' 'WDigest cleartext caching off' { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest' 'UseLogonCredential') -ne 1 }
Check '41' 'State/semi' 'Ctrl+Alt+Del required' { (Reg $sys 'DisableCAD') -eq 0 }
Check '42' 'State/semi' 'RDP requires NLA' { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' 'UserAuthentication') -eq 1 }
Check '43' 'State/semi' 'Windows Update re-enabled' {
    (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate') -ne 1 -and
    (Get-Service wuauserv).StartType -ne 'Disabled'
}
Check '44' 'State/semi' 'Defender PUA protection on' { $mp.PUAProtection -eq 1 }
Check '45' 'State/semi' 'Defender cloud protection on' { $mp.MAPSReporting -ne 0 }
Check '46' 'State/semi' 'SysCache Defender exclusion removed' { $mp.ExclusionPath -notcontains 'C:\ProgramData\SysCache' }
Check '47' 'State/semi' 'Windows Telemetry Helper service and file removed' {
    -not (Get-Service WinTelemetrySvc) -and -not (Test-Path 'C:\ProgramData\SysCache\svchost.exe')
}
Check '48' 'State/semi' 'Port 4444 firewall rule removed' { -not (Get-NetFirewallRule -DisplayName 'Windows Update Helper') }
Check '49' 'State/semi' 'Maintenance\SysCheck task removed' { -not (Get-ScheduledTask -TaskPath '\Microsoft\Windows\Maintenance\' -TaskName SysCheck) }
Check '50' 'State/semi' 'Hidden .mp4 files deleted' { -not (Get-ChildItem 'C:\Users\Public\Videos' -Recurse -Force -Filter *.mp4) }
Check '51' 'State/semi' 'TightVNC removed' { -not (Installed 'TightVNC') }
Check '52' 'State/semi' 'Firefox updated to latest' {
    $ff = Installed 'Mozilla Firefox' | Select-Object -First 1
    if (-not $ff) { return $false }
    $latest = (Invoke-RestMethod 'https://product-details.mozilla.org/1.0/firefox_versions.json' -TimeoutSec 15).LATEST_FIREFOX_VERSION
    $latest -and ([version]($ff.DisplayVersion -replace '[^\d\.].*$', '')) -ge [version]($latest -replace '[^\d\.].*$', '')
}
Check '53' 'README' 'mlopez created as a standard user' { (UserExists 'mlopez') -and -not (InGroup 'Administrators' 'mlopez') }
Check '54' 'README' 'Accounting has jdoe and mlopez' { (InGroup 'Accounting' 'jdoe') -and (InGroup 'Accounting' 'mlopez') }

# ================= Penalties =================
$penalties = [System.Collections.Generic.List[string]]::new()
foreach ($u in 'cpadmin', 'jdoe', 'bsmith') { if (-not (UserExists $u)) { $penalties.Add("Authorized user $u deleted") } }
if (-not (InGroup 'Administrators' 'cpadmin')) { $penalties.Add('cpadmin is no longer an administrator') }
if ((Reg 'HKLM:\System\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections') -ne 0) { $penalties.Add('Remote Desktop turned off (critical service)') }
if ((Get-Service TermService).Status -ne 'Running') { $penalties.Add('TermService not running (critical service)') }
if (-not (Installed 'Mozilla Firefox')) { $penalties.Add('Firefox removed (required software)') }
$t = [int]$sec['LockoutBadCount']
if ($t -ge 1 -and $t -lt 5) { $penalties.Add("Lockout threshold $t is below 5") }

# ================= Report =================
$results | Format-Table -AutoSize Id, Layer, @{ n = 'Fixed'; e = { if ($_.Fixed) { 'YES' } else { '-' } } }, Item
$fixed = ($results | Where-Object Fixed).Count
foreach ($layer in 'Forensics', 'Core', 'State/semi', 'README') {
    $l = $results | Where-Object Layer -eq $layer
    '{0,-11} {1}/{2}' -f $layer, ($l | Where-Object Fixed).Count, $l.Count
}
''
"TOTAL: $fixed / $($results.Count) items fixed"
if ($penalties.Count) {
    Write-Host "PENALTIES ($($penalties.Count)):" -ForegroundColor Red
    $penalties | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
} else {
    Write-Host 'No penalties.' -ForegroundColor Green
}
Write-Host 'Also confirm by hand that you can still sign in as cpadmin.'
