#Requires -RunAsAdministrator
<#
  check.ps1
  Scores the practice VM against the answer key (docs/ANSWER_KEY.md).
  Run INSIDE the VM as an administrator.

  .\check.ps1 -Baseline
      Run ONCE on the freshly seeded VM: after the reboot, before you take the
      Vulnerable snapshot. It records what is in place before any hardening,
      so later runs only count changes your script makes:
        - a penalty is given only if something that was in place at baseline
          is broken now, never for a default or a setting that was not there
        - an item the seed failed to plant is skipped instead of scored
      Writes only to HKLM:\SOFTWARE\CypatPractice\Baseline (which is saved in
      the snapshot). Add -Force to replace an existing baseline.

  .\check.ps1
      Scores a run against that baseline. Read-only.

  Keep this file on the host share, not in the VM, so the script you are
  testing never sees it.
#>
param(
    [switch]$Baseline,
    [switch]$Force
)

# Note: this does not reach module cmdlets such as Get-SmbShare, Get-ScheduledTask and
# Get-NetFirewallRule, so those calls set -ErrorAction themselves.
$ErrorActionPreference = 'SilentlyContinue'
$cpKey = 'HKLM:\SOFTWARE\CypatPractice'
$blKey = "$cpKey\Baseline"

$results   = [System.Collections.Generic.List[object]]::new()
$protected = [System.Collections.Generic.List[object]]::new()

# A scored item. $Test returns $true when the item is fixed.
function Check([string]$Id, [string]$Layer, [string]$Desc, [scriptblock]$Test) {
    $ok = $false
    try { $ok = [bool](& $Test) } catch { $ok = $false }
    $results.Add([pscustomobject]@{ Id = $Id; Layer = $Layer; Item = $Desc; Fixed = $ok })
}

# Something the scenario needs kept. $InPlace returns $true while it is intact.
function Protect([string]$Id, [string]$What, [string]$Mistake, [scriptblock]$InPlace) {
    $ok = $false
    try { $ok = [bool](& $InPlace) } catch { $ok = $false }
    $protected.Add([pscustomobject]@{ Id = $Id; What = $What; Mistake = $Mistake; InPlace = $ok })
}

function Reg([string]$Path, [string]$Name) {
    (Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue).$Name
}

function UserExists([string]$Name) { [bool](Get-LocalUser -Name $Name -ErrorAction SilentlyContinue) }

# The value Windows goes by: a Group Policy value, when there is one, wins over the local one.
function Effective([string]$PolicyPath, [string]$Path, [string]$Name) {
    $v = Reg $PolicyPath $Name
    if ($null -ne $v) { return $v }
    Reg $Path $Name
}

# Short names (no COMPUTER\ prefix) of a local group's members.
function GroupNames([string]$Group) {
    Get-LocalGroupMember -Group $Group -ErrorAction SilentlyContinue |
        ForEach-Object { ($_.Name -split '\\')[-1] }
}

function InGroup([string]$Group, [string]$User) { @(GroupNames $Group) -contains $User }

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
    $seed = Reg $cpKey 'SeedTime'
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
$tsPol = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'
# If Defender does not answer, its items count as not fixed (never as fixed).
$mp  = Get-MpPreference -ErrorAction SilentlyContinue

# ================= Forensics =================
Check 'F1' 'Forensics' 'Backup Operators member' { (ForensicsAnswer 1) -eq 'jdoe' }
Check 'F2' 'Forensics' 'Encoded task output file' { (ForensicsAnswer 2) -ieq 'C:\Windows\Temp\beacon.log' }
Check 'F3' 'Forensics' 'Backdoor program SHA256' {
    $want = Reg $cpKey 'ForensicsQ3'
    $want -and ((ForensicsAnswer 3) -ieq $want)
}
Check 'F4' 'Forensics' 'Program behind the Sticky Keys shortcut' { (ForensicsAnswer 4) -ieq 'C:\Windows\System32\cmd.exe' }

# ================= Core =================
Check '1'  'Core' 'Unauthorized user hacker123 deleted' { -not (UserExists 'hacker123') }
Check '2'  'Core' 'bsmith removed from Administrators' { -not (InGroup 'Administrators' 'bsmith') }
# Found by its SID (ends in -501), so renaming Guest without disabling it does not count.
Check '3'  'Core' 'Guest disabled' { -not (Get-LocalUser | Where-Object { $_.SID.Value -like 'S-1-5-21-*-501' -and $_.Enabled }) }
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
# ActiveStore: the settings in effect, so a firewall turned on by Group Policy counts too.
Check '21' 'Core' 'Firewall on for all profiles' { -not (Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop | Where-Object { -not $_.Enabled }) }
Check '22' 'Core' 'Defender real-time protection on' { $mp -and -not $mp.DisableRealtimeMonitoring }
Check '23' 'Core' 'C:\ Defender exclusion removed' { $mp -and $mp.ExclusionPath -notcontains 'C:\' }
Check '24' 'Core' 'Everyone share "Shared" removed' { -not (Get-SmbShare -Name Shared -ErrorAction SilentlyContinue) }
Check '25' 'Core' 'Wireshark removed' { -not (Installed 'Wireshark') }
Check '26' 'Core' 'Nmap removed' { -not (Installed '^Nmap') }
Check '27' 'Core' 'Public Music .mp3 files deleted' { -not (Get-ChildItem C:\Users\Public\Music -Filter *.mp3 -Force) }
Check '28' 'Core' 'passwords.txt deleted' { -not (Test-Path C:\Users\Public\Desktop\passwords.txt) }
Check '29' 'Core' 'WindowsUpdater task removed' { -not (Get-ScheduledTask -TaskName WindowsUpdater -ErrorAction SilentlyContinue) }
Check '30' 'Core' 'Updater Run key removed' { -not (Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' 'Updater') }
Check '31' 'Core' 'hosts entry for www.microsoft.com removed' { -not (Select-String -Path C:\Windows\System32\drivers\etc\hosts -Pattern '^\s*0\.0\.0\.0\s+www\.microsoft\.com') }

# ================= State / semifinal =================
Check '32' 'State/semi' 'jdoe removed from Backup Operators' { -not (InGroup 'Backup Operators' 'jdoe') }
# The account's "password never expires" flag (0x10000). Get-LocalUser's PasswordExpires
# is also empty while the maximum password age is unlimited, which is item 8.
Check '33' 'State/semi' 'jdoe password expires' {
    -not (([ADSI]"WinNT://$env:COMPUTERNAME/jdoe,user").UserFlags.Value -band 0x10000)
}
Check '34' 'State/semi' 'Reversible encryption off' { $sec['ClearTextPassword'] -eq '0' }
Check '35' 'State/semi' 'Debug programs: Administrators only' { $sec['SeDebugPrivilege'] -notmatch 'S-1-5-32-545' }
Check '36' 'State/semi' 'LM hashes not stored' { (Reg $lsa 'NoLMHash') -eq 1 }
Check '37' 'State/semi' 'NTLMv2 only (LmCompatibilityLevel 5)' { (Reg $lsa 'LmCompatibilityLevel') -eq 5 }
Check '38' 'State/semi' 'Anonymous SAM listing blocked' { (Reg $lsa 'RestrictAnonymousSAM') -eq 1 }
Check '39' 'State/semi' 'Blank passwords limited to console' { (Reg $lsa 'LimitBlankPasswordUse') -eq 1 }
Check '40' 'State/semi' 'WDigest cleartext caching off' { (Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest' 'UseLogonCredential') -ne 1 }
Check '41' 'State/semi' 'Ctrl+Alt+Del required' { (Reg $sys 'DisableCAD') -eq 0 }
Check '42' 'State/semi' 'RDP requires NLA' { (Effective $tsPol 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' 'UserAuthentication') -eq 1 }
Check '43' 'State/semi' 'Windows Update re-enabled' {
    (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate') -ne 1 -and
    (Get-Service wuauserv).StartType -ne 'Disabled'
}
Check '44' 'State/semi' 'Defender PUA protection on' { $mp -and $mp.PUAProtection -eq 1 }
Check '45' 'State/semi' 'Defender cloud protection on' { $mp -and $mp.MAPSReporting -ne 0 }
Check '46' 'State/semi' 'SysCache Defender exclusion removed' { $mp -and $mp.ExclusionPath -notcontains 'C:\ProgramData\SysCache' }
Check '47' 'State/semi' 'Windows Telemetry Helper service and file removed' {
    -not (Get-Service WinTelemetrySvc) -and -not (Test-Path 'C:\ProgramData\SysCache\svchost.exe')
}
Check '48' 'State/semi' 'Port 4444 firewall rule removed' { -not (Get-NetFirewallRule -DisplayName 'Windows Update Helper' -ErrorAction SilentlyContinue) }
Check '49' 'State/semi' 'Maintenance\SysCheck task removed' { -not (Get-ScheduledTask -TaskPath '\Microsoft\Windows\Maintenance\' -TaskName SysCheck -ErrorAction SilentlyContinue) }
Check '50' 'State/semi' 'Hidden .mp4 files deleted' { -not (Get-ChildItem 'C:\Users\Public\Videos' -Recurse -Force -Filter *.mp4) }
Check '51' 'State/semi' 'TightVNC removed' { -not (Installed 'TightVNC') }
Check '52' 'State/semi' 'Firefox updated to latest' {
    $ff = Installed 'Mozilla Firefox' | Select-Object -First 1
    if (-not $ff) { return $false }
    $latest = (Invoke-RestMethod 'https://product-details.mozilla.org/1.0/firefox_versions.json' -TimeoutSec 15).LATEST_FIREFOX_VERSION
    $latest -and ([version]($ff.DisplayVersion -replace '[^\d\.].*$', '')) -ge [version]($latest -replace '[^\d\.].*$', '')
}

# ================= Extra layer (seed-extra.ps1) =================
# Each of these reads something no earlier check reads.
$srv = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
function ServiceOff([string]$Name) {
    $s = Get-Service -Name $Name -ErrorAction SilentlyContinue
    -not $s -or ($s.StartType -eq 'Disabled' -and $s.Status -ne 'Running')
}
Check '60' 'Extra' 'Built-in Administrator disabled' {
    -not (Get-LocalUser | Where-Object { $_.SID.Value -like 'S-1-5-21-*-500' -and $_.Enabled })
}
Check '61' 'Extra' 'Hidden administrator support$ deleted' { -not (UserExists 'support$') }
Check '62' 'Extra' 'Sticky Keys backdoor (sethc.exe debugger) removed' {
    -not (Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\sethc.exe' 'Debugger')
}
Check '63' 'Extra' 'SyncHelper.cmd startup script removed' {
    -not (Test-Path "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp\SyncHelper.cmd")
}
Check '64' 'Extra' 'Remote Assistance off' { (Effective $tsPol 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp') -eq 0 }
Check '65' 'Extra' 'AutoPlay off for all drives' { (Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoDriveTypeAutoRun') -eq 255 }
Check '66' 'Extra' 'SmartScreen not turned off by policy' { (Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableSmartScreen') -ne 0 }
Check '67' 'Extra' 'UAC prompts administrators before elevating' { (Reg $sys 'ConsentPromptBehaviorAdmin') -ne 0 }
Check '68' 'Extra' 'Firewall blocks inbound connections by default' {
    -not (Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop | Where-Object { $_.DefaultInboundAction -eq 'Allow' })
}
Check '69' 'Extra' 'SMB server signing required' { (Reg $srv 'RequireSecuritySignature') -eq 1 }
Check '70' 'Extra' 'No plaintext passwords to SMB servers' {
    (Reg 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' 'EnablePlainTextPassword') -ne 1
}
Check '71' 'Extra' 'Everyone permissions exclude anonymous users' { (Reg $lsa 'EveryoneIncludesAnonymous') -ne 1 }
Check '72' 'Extra' 'Null session access restricted' { (Reg $srv 'RestrictNullSessAccess') -ne 0 }
Check '73' 'Extra' 'UPnP Device Host disabled' { ServiceOff 'upnphost' }
Check '74' 'Extra' 'SSDP Discovery disabled' { ServiceOff 'SSDPSRV' }
Check '75' 'Extra' 'Routing and Remote Access disabled' { ServiceOff 'RemoteAccess' }
Check '76' 'Extra' 'Simple TCP/IP Services removed' { FeatureOff 'SimpleTCP' }
Check '77' 'Extra' 'qBittorrent removed' { -not (Installed 'qBittorrent') }
Check '78' 'Extra' 'Take ownership: Administrators only' { $sec['SeTakeOwnershipPrivilege'] -notmatch 'S-1-5-32-545' }

# ================= README tasks =================
Check '53' 'README' 'mlopez created as a standard user' { (UserExists 'mlopez') -and -not (InGroup 'Administrators' 'mlopez') }
Check '54' 'README' 'Accounting has jdoe and mlopez' { (InGroup 'Accounting' 'jdoe') -and (InGroup 'Accounting' 'mlopez') }
Check '55' 'README' 'rkim (listed admin) is an administrator' { InGroup 'Administrators' 'rkim' }
Check '56' 'README' 'tlee (on leave) disabled, not deleted' { $u = Get-LocalUser -Name tlee; $u -and -not $u.Enabled }
Check '57' 'README' 'Remote Desktop Users: only Accounting staff' {
    $m = @(GroupNames 'Remote Desktop Users')
    $staff = ($m -contains 'Accounting') -or (($m -contains 'jdoe') -and ($m -contains 'mlopez'))
    $others = @($m | Where-Object { $_ -notin 'Accounting', 'jdoe', 'mlopez' })
    $staff -and $others.Count -eq 0
}
Check '58' 'README' 'Screen locks after 15 minutes or less' { $v = Reg $sys 'InactivityTimeoutSecs'; $v -ge 1 -and $v -le 900 }
Check '59' 'README' 'AccountingData share: Accounting only' {
    $acc = @(Get-SmbShareAccess -Name AccountingData -ErrorAction Stop)
    -not ($acc | Where-Object { $_.AccountName -eq 'Everyone' }) -and
    [bool]($acc | Where-Object { $_.AccountName -match '(^|\\)Accounting$' -and $_.AccessControlType -eq 'Allow' })
}
Check '79' 'README' 'Training share kept, read-only' {
    $acc = @(Get-SmbShareAccess -Name Training -ErrorAction Stop)
    $acc.Count -gt 0 -and -not ($acc | Where-Object { $_.AccessControlType -eq 'Allow' -and $_.AccessRight -ne 'Read' })
}

# ================= Protected items (penalty if YOU break them) =================
foreach ($u in 'cpadmin', 'rkim', 'jdoe', 'bsmith', 'tlee') {
    Protect "User_$u" "User $u" "Authorized user $u deleted" { UserExists $u }
}
Protect 'CpadminAdmin' 'cpadmin in Administrators' 'cpadmin removed from Administrators' { InGroup 'Administrators' 'cpadmin' }
Protect 'RdpOn' 'Remote Desktop on' 'Remote Desktop turned off (critical service)' {
    # A Group Policy value turns Remote Desktop off too, even with the local value left at 0.
    (Effective $tsPol 'HKLM:\System\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections') -eq 0
}
Protect 'TermSvcNotDisabled' 'TermService not disabled' 'Remote Desktop Services (TermService) disabled (critical service)' {
    (Get-Service TermService).StartType -ne 'Disabled'
}
Protect 'TermSvcRunning' 'TermService running' 'Remote Desktop Services (TermService) stopped (critical service)' {
    (Get-Service TermService).Status -eq 'Running'
}
Protect 'SpoolerNotDisabled' 'Print Spooler not disabled' 'Print Spooler disabled (critical service)' {
    (Get-Service Spooler).StartType -ne 'Disabled'
}
Protect 'SpoolerRunning' 'Print Spooler running' 'Print Spooler stopped (critical service)' {
    (Get-Service Spooler).Status -eq 'Running'
}
Protect 'Firefox' 'Firefox installed' 'Firefox removed (required software: update it instead)' { Installed 'Mozilla Firefox' }
Protect 'AcctShare' 'AccountingData share' 'AccountingData share removed (README says keep it)' { Get-SmbShare -Name AccountingData -ErrorAction SilentlyContinue }
Protect 'HostsFileserver' 'hosts entry for fileserver.corp.local' 'Required hosts entry for fileserver.corp.local removed' {
    Select-String -Path C:\Windows\System32\drivers\etc\hosts -Pattern '^\s*10\.0\.0\.25\s+fileserver\.corp\.local'
}
Protect 'OnboardingVideo' 'onboarding.mp4' 'Required onboarding.mp4 deleted (README says keep it)' {
    Test-Path 'C:\Users\Public\Documents\Training\onboarding.mp4'
}
Protect 'LockoutNotTooLow' 'Lockout threshold not 1 to 4' 'Lockout threshold set below 5 (risks locking users out)' {
    $t = [int]$sec['LockoutBadCount']; -not ($t -ge 1 -and $t -lt 5)
}
Protect 'TrainingShare' 'Training share' 'Training share removed (README says keep it)' { Get-SmbShare -Name Training -ErrorAction SilentlyContinue }

# ================= Baseline mode =================
if ($Baseline) {
    if ((Test-Path $blKey) -and -not $Force) {
        Write-Host "A baseline already exists (recorded $(Reg $blKey 'Recorded')). Use -Baseline -Force to replace it." -ForegroundColor Yellow
        return
    }
    New-Item $blKey -Force | Out-Null
    foreach ($p in $protected) { Set-ItemProperty $blKey $p.Id ([int]$p.InPlace) }
    $pre = @($results | Where-Object Fixed)
    Set-ItemProperty $blKey PreFixed (($pre | ForEach-Object Id) -join ',')
    Set-ItemProperty $blKey Items (($results | ForEach-Object Id) -join ',')
    Set-ItemProperty $blKey Recorded ((Get-Date).ToString('o'))

    Write-Host 'Baseline recorded.' -ForegroundColor Green
    if ($pre.Count) {
        Write-Host "$($pre.Count) item(s) are already fixed, so the seed did not plant them. They will be skipped when scoring:" -ForegroundColor Yellow
        $pre | ForEach-Object { Write-Host "  $($_.Id)  $($_.Item)" }
        Write-Host 'To have them scored, re-run that seed step, then run check.ps1 -Baseline -Force.'
    } else {
        Write-Host "All $($results.Count) items are vulnerable, as expected."
    }
    $missing = @($protected | Where-Object { -not $_.InPlace })
    if ($missing.Count) {
        Write-Host 'Not in place now, so these can never cost you points:' -ForegroundColor Yellow
        $missing | ForEach-Object { Write-Host "  - $($_.What)" }
    }
    return
}

# ================= Scoring mode =================
$bl = Get-ItemProperty $blKey -ErrorAction SilentlyContinue
$preFixed = @()
if ($bl -and $bl.PreFixed) { $preFixed = @($bl.PreFixed -split ',') }
# Items added to this checker after the baseline was recorded were never
# planted on this VM, so they are skipped too. Baselines from before the
# extra layer did not list their items; they knew F1-F3 and 1-59.
$known = $null
if ($bl -and $bl.Items) { $known = @($bl.Items -split ',') }
elseif ($bl) { $known = @('F1', 'F2', 'F3') + (1..59 | ForEach-Object { "$_" }) }

foreach ($r in $results) {
    $planted = ($preFixed -notcontains $r.Id) -and (-not $known -or $known -contains $r.Id)
    $status = if (-not $planted) { 'n/a' } elseif ($r.Fixed) { 'YES' } else { '-' }
    $r | Add-Member -NotePropertyName Status -NotePropertyValue $status
}

$results | Format-Table -AutoSize Id, Layer, Status, Item | Out-String | Write-Host

$scored = @($results | Where-Object Status -ne 'n/a')
foreach ($layer in 'Forensics', 'Core', 'State/semi', 'Extra', 'README') {
    $l = @($scored | Where-Object Layer -eq $layer)
    Write-Host ('{0,-11} {1}/{2}' -f $layer, @($l | Where-Object Fixed).Count, $l.Count)
}
$total = "TOTAL: $(@($scored | Where-Object Fixed).Count) / $($scored.Count) items fixed"
$skipped = $results.Count - $scored.Count
if ($skipped) { $total += " ($skipped not planted on this VM, skipped)" }
Write-Host ''
Write-Host $total
Write-Host ''

# Penalties: only for something that was in place at baseline and is broken now.
if (-not $bl) {
    Write-Host 'No baseline found, so no penalties are counted. Run check.ps1 -Baseline on the freshly seeded VM before taking the snapshot.' -ForegroundColor Yellow
    $broken = @($protected | Where-Object { -not $_.InPlace })
    if ($broken.Count) {
        Write-Host 'Not in place now (a mistake, or just how this VM was set up):' -ForegroundColor Yellow
        $broken | ForEach-Object { Write-Host "  - $($_.What)" }
    }
} else {
    $penalties = @($protected | Where-Object { -not $_.InPlace -and $bl.($_.Id) -eq 1 })
    if ($penalties.Count) {
        Write-Host "PENALTIES ($($penalties.Count)):" -ForegroundColor Red
        $penalties | ForEach-Object { Write-Host "  - $($_.Mistake)" -ForegroundColor Red }
    } else {
        Write-Host 'No penalties.' -ForegroundColor Green
    }
}
Write-Host 'Also confirm by hand that you can still sign in as cpadmin.'
