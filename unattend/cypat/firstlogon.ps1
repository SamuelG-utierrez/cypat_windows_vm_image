<#
  firstlogon.ps1
  Runs once, at cpadmin's first sign-in, called from autounattend.xml.
  Installs VMware Tools from the attached Tools disc (windows.iso), then
  restarts so the Tools drivers load.
  Log: C:\Windows\Temp\cypat-firstlogon.log
#>
Start-Transcript -Path 'C:\Windows\Temp\cypat-firstlogon.log' -Append | Out-Null

# Find the VMware Tools disc by its volume label. Fallback: a drive with the
# Tools installer that is not the Windows install disc (that one has \sources).
$root = Get-Volume |
    Where-Object { $_.DriveLetter -and $_.FileSystemLabel -like 'VMware Tools*' } |
    ForEach-Object { "$($_.DriveLetter):\" } |
    Select-Object -First 1
if (-not $root) {
    $root = Get-PSDrive -PSProvider FileSystem |
        ForEach-Object Root |
        Where-Object {
            (Test-Path (Join-Path $_ 'setup64.exe')) -or
            ((Test-Path (Join-Path $_ 'setup.exe')) -and -not (Test-Path (Join-Path $_ 'sources')))
        } |
        Select-Object -First 1
}

$exe = $null
if ($root) {
    $exe = 'setup64.exe', 'setup.exe' |
        ForEach-Object { Join-Path $root $_ } |
        Where-Object { Test-Path $_ } |
        Select-Object -First 1
}

if ($exe) {
    Write-Host "Installing VMware Tools from $exe"
    # ADDLOCAL=ALL keeps Shared Folders, which the test loop uses.
    # REBOOT=R stops the installer rebooting on its own; we restart below.
    Start-Process -FilePath $exe -ArgumentList '/S /v "/qn REBOOT=R ADDLOCAL=ALL"' -Wait
    Write-Host 'VMware Tools installed. Restarting in 10 seconds.'
    Stop-Transcript | Out-Null
    Start-Sleep -Seconds 10
    Restart-Computer -Force
} else {
    Write-Warning 'VMware Tools disc not found. Install it from the VM menu: Install VMware Tools.'
    Stop-Transcript | Out-Null
}
