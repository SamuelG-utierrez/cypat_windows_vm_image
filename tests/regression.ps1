#Requires -RunAsAdministrator
<#
  regression.ps1
  Run by the GitHub check on a throwaway Windows runner. Never run it on a
  real computer: it runs the seed scripts.

  1. Seeds the core and state/semifinal layers and records a baseline (A).
  2. Seeds the extra layer and records the baseline again (B). Fails if the
     extra layer fixed anything, or changed any earlier item or protected
     item: a new layer must not touch what was already there.
  3. Fails if any item, old or new, did not plant.
  4. Runs solve.ps1 and fails unless check.ps1 sees every planted item fixed
     and no penalties.
  Items in runner-skips.txt (things a GitHub runner cannot plant or fix) are
  reported but do not fail the check.
#>
param([string]$SkipFile = (Join-Path $PSScriptRoot 'runner-skips.txt'))

$ErrorActionPreference = 'Continue'
$repo = Split-Path -Parent $PSScriptRoot
# What seed-extra.ps1 plants. Everything else belongs to the earlier layers.
$extraItems = @('F4') + (60..79 | ForEach-Object { "$_" })
$extraProtects = @('TrainingShare')
$failures = New-Object System.Collections.Generic.List[string]

function Fail([string]$Text) { $failures.Add($Text); Write-Host "::error::$Text" }

# Stops a process and every process it started.
function Stop-Tree([int]$Id) {
    Get-CimInstance Win32_Process -Filter "ParentProcessId = $Id" -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Tree $_.ProcessId }
    Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue
}

# Runs a script in its own PowerShell and shows its output as it goes. If it
# is still running after $Minutes it is stopped and the check fails, so a hung
# installer shows up in minutes instead of using up the job's whole time.
# A small wrapper turns every stream (errors, warnings, Write-Host) into text
# lines in order, with no progress records.
function Invoke-Script([string]$Path, [string[]]$Arguments = @(), [int]$Minutes = 20) {
    $name = Split-Path -Leaf $Path
    Write-Host "== $name $($Arguments -join ' ')" -ForegroundColor Cyan
    $log = Join-Path $env:TEMP ('{0}-{1}' -f $name, [guid]::NewGuid().ToString('N'))
    Set-Content "$log.ps1" -Encoding ASCII -Value @(
        "`$ProgressPreference = 'SilentlyContinue'"
        "& '$Path' $($Arguments -join ' ') *>&1 | Out-String -Stream -Width 300"
    )
    $p = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$log.ps1" `
        -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err" -NoNewWindow -PassThru
    $stop = (Get-Date).AddMinutes($Minutes)
    $shown = 0
    do {
        $done = $p.WaitForExit(10000)
        $lines = @(Get-Content "$log.out" -ErrorAction SilentlyContinue)
        # The last line may still be being written: it is shown on the next pass.
        $upto = if ($done) { $lines.Count } else { $lines.Count - 1 }
        for (; $shown -lt $upto; $shown++) { Write-Host "   $($lines[$shown])" }
        if (-not $done -and (Get-Date) -gt $stop) {
            Stop-Tree $p.Id
            Fail "$name was still running after $Minutes minutes, so it was stopped"
            break
        }
    } until ($done)
    Get-Content "$log.err" -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "   $_" }
}

# Records a baseline and returns what it holds: every item, the items that
# are fixed, and whether each protected item is in place.
function Get-State {
    Invoke-Script "$repo\check\check.ps1" @('-Baseline', '-Force') 10
    $bl = Get-ItemProperty 'HKLM:\SOFTWARE\CypatPractice\Baseline'
    $protects = @{}
    foreach ($p in $bl.PSObject.Properties) {
        if ($p.Name -notin 'Items', 'PreFixed', 'Recorded' -and $p.Name -notlike 'PS*') { $protects[$p.Name] = [int]$p.Value }
    }
    [pscustomobject]@{
        Items    = @("$($bl.Items)" -split ',' | Where-Object { $_ })
        Fixed    = @("$($bl.PreFixed)" -split ',' | Where-Object { $_ })
        Protects = $protects
    }
}

$skip = @{}
if (Test-Path $SkipFile) {
    Get-Content $SkipFile | Where-Object { $_ -notmatch '^\s*(#|$)' } | ForEach-Object {
        $id, $why = $_.Trim() -split '\s+', 2
        $skip[$id] = $why
    }
}

Write-Host '== Accounts on this runner'
Get-LocalUser | Format-Table Name, Enabled, SID -AutoSize | Out-String | Write-Host
Write-Host "Running as $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"

# Windows 11 has password complexity off by default; Windows Server, which the
# runner is, has it on, and then seed-core cannot blank cpadmin's password.
# Match the VM.
$inf = "$env:TEMP\runner-policy.inf"
Set-Content $inf -Encoding Unicode -Value @(
    '[Unicode]', 'Unicode=yes', '[Version]', 'signature="$CHICAGO$"', 'Revision=1',
    '[System Access]', 'PasswordComplexity = 0'
)
secedit /configure /db "$env:TEMP\runner-policy.sdb" /cfg $inf /areas SECURITYPOLICY | Out-Null

# cpadmin is the competition user that the VM's answer file creates. (Not net
# user: it stops to ask about any password longer than 14 characters.)
New-LocalUser -Name cpadmin -Password (ConvertTo-SecureString 'Cypat-Practice1' -AsPlainText -Force) | Out-Null
Add-LocalGroupMember -Group Administrators -Member cpadmin

Invoke-Script "$repo\seed\seed-core.ps1" -Minutes 40
Invoke-Script "$repo\seed\seed-advanced.ps1" -Minutes 30
$a = Get-State
Invoke-Script "$repo\seed\seed-extra.ps1" -Minutes 20
$b = Get-State

Write-Host '== Did the extra layer leave the earlier items alone?' -ForegroundColor Cyan
foreach ($id in $b.Items) {
    $was = $a.Fixed -contains $id
    $now = $b.Fixed -contains $id
    if (-not $was -and $now) { Fail "seed-extra.ps1 fixed item $id" }
    elseif ($extraItems -notcontains $id -and $was -ne $now) { Fail "seed-extra.ps1 changed earlier item $id" }
}
foreach ($k in $a.Protects.Keys) {
    if ($extraProtects -notcontains $k -and $a.Protects[$k] -ne $b.Protects[$k]) { Fail "seed-extra.ps1 changed protected item $k" }
}

Write-Host '== Did every item plant?' -ForegroundColor Cyan
foreach ($id in $b.Fixed) {
    if ($skip.ContainsKey($id)) { Write-Host "   not planted here, as expected: $id ($($skip[$id]))" }
    else { Fail "item $id was not planted" }
}
foreach ($k in $b.Protects.Keys) {
    if ($b.Protects[$k] -ne 1) {
        if ($skip.ContainsKey($k)) { Write-Host "   protected item not in place here, as expected: $k ($($skip[$k]))" }
        else { Fail "protected item $k was not in place after seeding" }
    }
}

Invoke-Script "$PSScriptRoot\solve.ps1" -Minutes 40

Write-Host '== Score after solve.ps1' -ForegroundColor Cyan
$score = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$repo\check\check.ps1" 2>&1 | ForEach-Object { "$_" })
$score | ForEach-Object { Write-Host "   $_" }
if (-not ($score | Where-Object { $_ -match '^No penalties\.' })) { Fail 'check.ps1 reported penalties after solve.ps1' }

$c = Get-State
foreach ($id in $b.Items) {
    if ($b.Fixed -notcontains $id -and $c.Fixed -notcontains $id) {
        if ($skip.ContainsKey($id)) { Write-Host "   not fixable here, as expected: $id ($($skip[$id]))" }
        else { Fail "solve.ps1 did not fix item $id, or check.ps1 does not see the fix" }
    }
}
foreach ($k in $b.Protects.Keys) {
    if ($b.Protects[$k] -eq 1 -and $c.Protects[$k] -ne 1) { Fail "solve.ps1 broke protected item $k" }
}

$planted = @($b.Items | Where-Object { $b.Fixed -notcontains $_ }).Count
Write-Host ''
Write-Host "$($b.Items.Count) items, $planted planted on this runner, $($failures.Count) problem(s)."
if ($failures.Count) { $failures | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }; exit 1 }
Write-Host 'Every item planted, the extra layer changed nothing earlier, and every item can be fixed without a penalty.' -ForegroundColor Green
exit 0
