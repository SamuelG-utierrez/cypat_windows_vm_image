<#
    guest-build.ps1
    Runs INSIDE the practice VM while build-vm.ps1 builds it. You never run this yourself:
    build-vm.ps1 puts it on the build disc, and the answer file starts it at cpadmin's first
    sign-in.

    Stages (the next one is kept in C:\CypatBuild\stage.txt):
      Start     copy the build files to C:\CypatBuild, install VMware Tools, wait for Tamper
                Protection to be turned off, set up automatic sign-in, restart
      Updates   install Windows updates, restarting between rounds (up to 4 rounds)
      Seed      run seed-core.ps1, seed-advanced.ps1 and seed-extra.ps1, then restart
      Baseline  at startup, as SYSTEM (cpadmin's password is blank by then, so it cannot sign
                in by itself): run check.ps1 -Baseline, remove everything the build added,
                shut down

    Progress goes to build-vm.ps1 on the host through the guestinfo.cpstate variable.
    Log: C:\CypatBuild\build.log. The folder is deleted when the build succeeds.
#>
param([string]$Stage)

$ErrorActionPreference = 'Continue'
$Root = 'C:\CypatBuild'
$StageFile = Join-Path $Root 'stage.txt'
$Log = Join-Path $Root 'build.log'
$LogonTask = 'CyberPatriot practice build'
$StartupTask = 'CyberPatriot practice baseline'
$Winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
$PowerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$VmToolsd = Join-Path $env:ProgramFiles 'VMware\VMware Tools\vmtoolsd.exe'
$MaxUpdateRounds = 4

function Say([string]$Text, [string]$Color = 'Cyan') {
    Write-Host "[$(Get-Date -Format 'HH:mm:ss')] $Text" -ForegroundColor $Color
}

# Tells build-vm.ps1 on the host how far the build is (it reads guestinfo variables with vmrun).
function Set-GuestVar([string]$Name, [string]$Value) {
    if (-not (Test-Path -LiteralPath $VmToolsd)) { return }
    if (-not $Value) { $Value = '-' }
    & $VmToolsd --cmd "info-set guestinfo.$Name $Value" 2>&1 | Out-Null
}

function Set-Stage([string]$Name) { Set-Content -LiteralPath $StageFile -Value $Name -Encoding ASCII }

function Stop-Build([string]$Why) {
    Say "BUILD STOPPED: $Why" Red
    Say "Details are in $Log." Red
    Set-GuestVar 'cpstate' "failed: $Why"
    Stop-Transcript | Out-Null
    if ([Environment]::UserInteractive) { Read-Host 'Press Enter to close this window' | Out-Null }
    exit 1
}

function Restart-Build([string]$NextStage) {
    Set-Stage $NextStage
    Set-GuestVar 'cpstate' 'restarting'
    Say 'Restarting in 15 seconds. The build carries on after the restart.'
    Stop-Transcript | Out-Null
    & shutdown.exe /r /t 15 /f | Out-Null
    exit 0
}

function Set-RegString([string]$Name, [string]$Value) {
    New-ItemProperty -LiteralPath $Winlogon -Name $Name -Value $Value -PropertyType String -Force | Out-Null
}

function Find-ToolsInstaller {
    # The VMware Tools disc by its volume label; otherwise a drive with the Tools installer that is
    # not the Windows install disc (that one has \sources).
    $root = Get-Volume -ErrorAction SilentlyContinue |
        Where-Object { $_.DriveLetter -and $_.FileSystemLabel -like 'VMware Tools*' } |
        ForEach-Object { "$($_.DriveLetter):\" } | Select-Object -First 1
    if (-not $root) {
        $root = Get-PSDrive -PSProvider FileSystem | ForEach-Object Root | Where-Object {
            (Test-Path -LiteralPath (Join-Path $_ 'setup64.exe')) -or
            ((Test-Path -LiteralPath (Join-Path $_ 'setup.exe')) -and -not (Test-Path -LiteralPath (Join-Path $_ 'sources')))
        } | Select-Object -First 1
    }
    if (-not $root) { return $null }
    'setup64.exe', 'setup.exe' | ForEach-Object { Join-Path $root $_ } |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

function Get-TamperProtected {
    try { return [bool](Get-MpComputerStatus -ErrorAction Stop).IsTamperProtected } catch { return $null }
}

function Wait-TamperProtectionOff {
    $since = Get-Date
    $on = Get-TamperProtected
    while ($null -eq $on -and ((Get-Date) - $since).TotalMinutes -lt 3) { Start-Sleep -Seconds 10; $on = Get-TamperProtected }
    if ($null -eq $on) { Say 'Could not read the Defender status; carrying on.' Yellow; return }
    if (-not $on) { return }
    Set-GuestVar 'cpstate' 'tamper'
    Say 'ACTION NEEDED: turn off Tamper Protection.' Yellow
    Say '  Windows Security is opening on "Virus & threat protection settings".' Yellow
    Say '  Switch Tamper Protection to Off and click Yes. The build carries on by itself.' Yellow
    Say '  (Windows does not let a script change this, and the seed scripts need it off.)' Yellow
    Start-Process 'windowsdefender://threatsettings'
    $opened = Get-Date
    while ((Get-TamperProtected) -ne $false) {
        Start-Sleep -Seconds 5
        if (((Get-Date) - $opened).TotalMinutes -ge 10) {
            Say 'Still waiting for Tamper Protection to be turned off...' Yellow
            Start-Process 'windowsdefender://threatsettings'
            $opened = Get-Date
        }
    }
    Say 'Tamper Protection is off.' Green
}

function Wait-Network {
    for ($i = 0; $i -lt 36; $i++) {
        try { [void][Net.Dns]::GetHostAddresses('www.microsoft.com'); return } catch { Start-Sleep -Seconds 5 }
    }
    Say 'No internet connection after 3 minutes; carrying on anyway.' Yellow
}

function Install-WindowsUpdates {
    $result = [pscustomobject]@{ Installed = 0; RebootRequired = $false }
    try {
        $session = New-Object -ComObject Microsoft.Update.Session
        $session.ClientApplicationID = 'CyberPatriot practice build'
        Say 'Searching for updates...'
        $found = $session.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
        $todo = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $found.Updates) {
            # Only what Windows would install by itself: no optional or preview updates, no
            # feature upgrades, nothing that asks questions.
            if ($u.InstallationBehavior.CanRequestUserInput -or -not $u.AutoSelectOnWebSites) { continue }
            $upgrade = $false
            foreach ($c in $u.Categories) { if ($c.Name -eq 'Upgrades') { $upgrade = $true } }
            if ($upgrade) { continue }
            if (-not $u.EulaAccepted) { $u.AcceptEula() }
            Say "  $($u.Title)"
            [void]$todo.Add($u)
        }
        if ($todo.Count -eq 0) { Say 'No updates to install.'; return $result }
        Say "Downloading $($todo.Count) update(s)..."
        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $todo
        [void]$downloader.Download()
        Say 'Installing...'
        $installer = $session.CreateUpdateInstaller()
        $installer.Updates = $todo
        $r = $installer.Install()
        for ($i = 0; $i -lt $todo.Count; $i++) {
            if ($r.GetUpdateResult($i).ResultCode -in 2, 3) { $result.Installed++ }   # succeeded, or with errors
        }
        $result.RebootRequired = [bool]$r.RebootRequired
        Say "Installed $($result.Installed) of $($todo.Count). Restart needed: $($result.RebootRequired)"
    } catch {
        Say "Windows Update failed: $($_.Exception.Message). Carrying on without it." Yellow
    }
    return $result
}

function Initialize-Winget {
    if (Get-Command winget.exe -ErrorAction SilentlyContinue) { return }
    Say 'Registering winget (App Installer)...'
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop }
    catch { Say "  $($_.Exception.Message)" Yellow }
    for ($i = 0; $i -lt 30 -and -not (Get-Command winget.exe -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 10 }
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        Say 'winget is not available, so Wireshark, Nmap, TightVNC and qBittorrent will not be installed.' Yellow
    }
}

function Invoke-Seed([string]$Name) {
    $script = Join-Path $Root "seed\$Name"
    $seedLog = Join-Path $Root ($Name -replace '\.ps1$', '.log')
    Set-GuestVar 'cpstate' "seeding: $Name"
    Say "Running $Name..."
    $command = "Start-Transcript -Path '$seedLog' | Out-Null; & '$script'; Stop-Transcript | Out-Null"
    $p = Start-Process -FilePath $PowerShellExe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$command`"" -NoNewWindow -PassThru
    $null = $p.Handle   # without this, Windows PowerShell 5.1 can lose the exit details
    if (-not $p.WaitForExit(60 * 60 * 1000)) {
        Say "$Name was still running after an hour. Stopping it and carrying on." Yellow
        & taskkill.exe /PID $p.Id /T /F | Out-Null
        return "$Name stopped after 60 min"
    }
    return "$Name finished"
}

# --- Run elevated --------------------------------------------------------------------------

$me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Asking for administrator rights...'
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($Stage) { $argList += " -Stage $Stage" }
    Start-Process -FilePath $PowerShellExe -ArgumentList $argList -Verb RunAs
    exit 0
}

if (-not $Stage) {
    if (Test-Path -LiteralPath $StageFile) { $Stage = "$(Get-Content -LiteralPath $StageFile -TotalCount 1)".Trim() } else { $Stage = 'Start' }
}
if ($Stage -eq 'Done') { exit 0 }
try { $Host.UI.RawUI.WindowTitle = "CyberPatriot practice build: $Stage" } catch { }
[void][IO.Directory]::CreateDirectory($Root)
Start-Transcript -Path $Log -Append | Out-Null
Say "CyberPatriot practice build, stage: $Stage"
Say 'Leave this window alone. The VM restarts by itself several times and shuts down when it is done.'

# --- Start: first sign-in --------------------------------------------------------------------

if ($Stage -eq 'Start') {
    # Keep the VM awake for the build; the Baseline stage puts the power settings back.
    & powercfg.exe /change standby-timeout-ac 0
    & powercfg.exe /change hibernate-timeout-ac 0
    & powercfg.exe /change monitor-timeout-ac 0

    # Copy the build files off the disc (build-vm.ps1 removes the disc at the end).
    if ($PSScriptRoot -ne $Root) {
        Copy-Item -Path (Join-Path $PSScriptRoot '*') -Destination $Root -Recurse -Force
        Remove-Item -LiteralPath (Join-Path $Root 'autounattend.xml') -Force -ErrorAction SilentlyContinue
        # Files copied from a disc are read-only. The forensics questions must stay editable.
        Get-ChildItem -LiteralPath $Root -Recurse -File | ForEach-Object { $_.IsReadOnly = $false }
    }
    $cfgFile = Join-Path $Root 'cp-config.json'
    if (-not (Test-Path -LiteralPath $cfgFile)) { Stop-Build "$cfgFile is missing" }
    $cfg = Get-Content -LiteralPath $cfgFile -Raw | ConvertFrom-Json

    Say 'Installing VMware Tools...'
    $toolsExe = Find-ToolsInstaller
    if (-not $toolsExe) { Stop-Build 'the VMware Tools disc was not found' }
    # ADDLOCAL=ALL keeps Shared Folders. REBOOT=R: this script restarts instead.
    Start-Process -FilePath $toolsExe -ArgumentList '/S /v "/qn REBOOT=R ADDLOCAL=ALL"' -Wait
    for ($i = 0; $i -lt 60 -and -not (Test-Path -LiteralPath $VmToolsd); $i++) { Start-Sleep -Seconds 5 }
    if (-not (Test-Path -LiteralPath $VmToolsd)) { Stop-Build 'VMware Tools did not install' }
    Set-GuestVar 'cpstate' 'tools'
    Say 'VMware Tools installed.' Green

    Wait-TamperProtectionOff

    # Run this script again, elevated, each time cpadmin signs in, until the seed stage.
    $account = "$env:COMPUTERNAME\$($cfg.User)"
    $action = New-ScheduledTaskAction -Execute $PowerShellExe -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$Root\guest-build.ps1`""
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $account
    $trigger.Delay = 'PT20S'
    $principal = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 12)
    Register-ScheduledTask -TaskName $LogonTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null

    # Sign in by itself after every restart (the answer file only covers a few sign-ins).
    Set-RegString 'AutoAdminLogon' '1'
    Set-RegString 'DefaultUserName' $cfg.User
    Set-RegString 'DefaultDomainName' $env:COMPUTERNAME
    Set-RegString 'DefaultPassword' $cfg.Password
    Remove-ItemProperty -LiteralPath $Winlogon -Name 'AutoLogonCount' -ErrorAction SilentlyContinue

    if ($cfg.SkipUpdates) { Restart-Build 'Seed' }
    Restart-Build 'Updates 1'
}

# --- Updates ---------------------------------------------------------------------------------

if ($Stage -like 'Updates*') {
    $round = 1
    if ($Stage -match '(\d+)') { $round = [int]$Matches[1] }
    Set-GuestVar 'cpstate' "updates $round"
    Say "Windows Update, round $round of up to $MaxUpdateRounds. This can take a while."
    Wait-Network
    $r = Install-WindowsUpdates
    if ($r.Installed -gt 0 -and $round -lt $MaxUpdateRounds) { Restart-Build "Updates $($round + 1)" }
    if ($r.RebootRequired) { Restart-Build 'Seed' }
    $Stage = 'Seed'
    Set-Stage $Stage
}

# --- Seed ------------------------------------------------------------------------------------

if ($Stage -eq 'Seed') {
    Set-GuestVar 'cpstate' 'seeding'
    Wait-TamperProtectionOff
    Wait-Network
    Initialize-Winget
    $results = @((Invoke-Seed 'seed-core.ps1'), (Invoke-Seed 'seed-advanced.ps1'), (Invoke-Seed 'seed-extra.ps1'))
    Set-Content -LiteralPath (Join-Path $Root 'seed-result.txt') -Value ($results -join ', ') -Encoding ASCII

    # seed-core.ps1 blanked cpadmin's password, so automatic sign-in stops here. The last stage
    # runs at startup as SYSTEM instead.
    $action = New-ScheduledTaskAction -Execute $PowerShellExe -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$Root\guest-build.ps1`" -Stage Baseline"
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2)
    Register-ScheduledTask -TaskName $StartupTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Set-RegString 'AutoAdminLogon' '0'
    Remove-ItemProperty -LiteralPath $Winlogon -Name 'DefaultPassword', 'AutoLogonCount' -ErrorAction SilentlyContinue

    Set-Stage 'Baseline'
    Set-GuestVar 'cpstate' 'restarting'
    Say 'Seeded. Restarting in 15 seconds to record the baseline.' Green
    Stop-Transcript | Out-Null
    # Restart first, then remove this sign-in task (removing it may end this script).
    & shutdown.exe /r /t 15 /f | Out-Null
    Unregister-ScheduledTask -TaskName $LogonTask -Confirm:$false -ErrorAction SilentlyContinue
    exit 0
}

# --- Baseline: at startup, as SYSTEM -----------------------------------------------------------

if ($Stage -eq 'Baseline') {
    Start-Sleep -Seconds 90   # let services finish starting so the baseline sees them running
    Set-GuestVar 'cpstate' 'baseline'
    & powercfg.exe /restoredefaultschemes
    Say 'Running check.ps1 -Baseline...'
    & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'check\check.ps1') -Baseline 2>&1 |
        ForEach-Object { Write-Host "$_" }
    $bl = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\CypatPractice\Baseline' -ErrorAction SilentlyContinue
    if (-not $bl) { Stop-Build 'check.ps1 -Baseline did not record a baseline' }
    Set-GuestVar 'cpprefixed' "$($bl.PreFixed)"
    Set-GuestVar 'cpseed' "$(Get-Content -LiteralPath (Join-Path $Root 'seed-result.txt') -ErrorAction SilentlyContinue)"

    # Remove what the build added: sign-in settings, the answer file copies (they hold the build
    # password), the scheduled tasks and C:\CypatBuild.
    Set-RegString 'AutoAdminLogon' '0'
    Remove-ItemProperty -LiteralPath $Winlogon -Name 'DefaultPassword', 'AutoLogonCount' -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath 'C:\Windows\Panther\unattend.xml', 'C:\Windows\Panther\Unattend\unattend.xml' -Force -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $LogonTask -Confirm:$false -ErrorAction SilentlyContinue

    Set-GuestVar 'cpstate' 'built'
    Say 'Built. Shutting down in 90 seconds so build-vm.ps1 can take the snapshot.' Green
    Stop-Transcript | Out-Null
    # Shut down first, then remove this startup task (removing it may end this script).
    & shutdown.exe /s /t 90 /f | Out-Null
    Set-Location -LiteralPath $env:SystemRoot
    Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $StartupTask -Confirm:$false -ErrorAction SilentlyContinue
    exit 0
}

Stop-Build "unknown stage '$Stage' in $StageFile"
