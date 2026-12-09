<#
.SYNOPSIS
    One command on your Windows PC: builds the CyberPatriot Windows 11 practice VM in VMware Workstation.

.DESCRIPTION
    1. Finds your Windows 11 ISO in Downloads, on the Desktop or next to this folder. If there is
       none, it opens Microsoft's download page and carries on once the download finishes.
    2. Creates the VM (2 CPUs, 4 GB memory, 64 GB disk, NAT network) in Documents\Virtual Machines,
       with this folder shared into it read-only (and your Cypat_windows_script folder, if it sits
       next to this one).
    3. Installs Windows 11 Pro with no questions asked and signs in as cpadmin.
    4. Inside the VM (vm\guest-build.ps1): installs VMware Tools, waits while you turn off Tamper
       Protection (the one step Windows does not let a script do), installs Windows updates, runs
       the three seed scripts, restarts and records the baseline (check.ps1 -Baseline).
    5. When the VM shuts itself down, takes out the install discs and takes the snapshot
       "Vulnerable - scenario 1", then starts the VM.

    Needs VMware Workstation Pro (free for personal use) on Windows. Takes about 1 to 2 hours,
    mostly Windows updates (-SkipUpdates saves most of that). You can watch it in VMware.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\build-vm.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\build-vm.ps1 -IsoPath D:\ISO\Win11_25H2_English_x64.iso -SkipUpdates
#>
[CmdletBinding()]
param(
    # The Windows 11 ISO. Default: the newest Windows 11 ISO in Downloads, on the Desktop or next to this folder.
    [string]$IsoPath,
    # Where the VM goes. Default: Documents\Virtual Machines\CyberPatriot Practice - Windows 11
    [string]$VmFolder,
    # Pro for Microsoft's regular ISO, Eval for the Windows 11 Enterprise evaluation ISO. Auto goes by the file name.
    [ValidateSet('Auto', 'Pro', 'Eval')][string]$Edition = 'Auto',
    # Your hardening script's folder, shared into the VM read-only. Default: a Cypat_windows_script folder next to this one.
    [string]$ScriptFolder,
    [ValidateRange(4096, 65536)][int]$MemoryMB = 4096,
    [ValidateRange(2, 16)][int]$Cpus = 2,
    [ValidateRange(64, 500)][int]$DiskGB = 64,
    # Skip Windows updates inside the VM (saves 30 to 60 minutes).
    [switch]$SkipUpdates,
    # Only make the build disc in -VmFolder, then stop. The repository's GitHub check uses this.
    [switch]$DiscOnly
)

$ErrorActionPreference = 'Stop'
$name = 'CyberPatriot Practice - Windows 11'
$snapshotName = 'Vulnerable - scenario 1'
$user = 'cpadmin'
$buildPassword = 'Cypat-Practice1'   # only during the build: seed-core.ps1 blanks it on purpose
$computerName = 'CP-PRACTICE'
$proKey = 'VK7JG-NPHTM-C97JM-9MPGT-3V66T'   # generic Windows 11 Pro key: picks the edition, does not activate
$isoPage = 'https://www.microsoft.com/software-download/windows11'
$repoShare = 'cypat_windows_vm_image'
if (-not $VmFolder) { $VmFolder = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "Virtual Machines\$name" }
$VmFolder = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($VmFolder).TrimEnd('\')
$vmx = Join-Path $VmFolder "$name.vmx"
$buildDir = Join-Path $VmFolder 'build'
$infoFile = Join-Path $VmFolder 'build-info.txt'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Say { param([string]$Text, [string]$Color = 'Cyan') Write-Host $Text -ForegroundColor $Color }

foreach ($f in 'vm\guest-build.ps1', 'seed\seed-core.ps1', 'seed\seed-advanced.ps1', 'seed\seed-extra.ps1', 'scenario\README.txt', 'check\check.ps1') {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $f))) { Say "$f is missing. Run build-vm.ps1 from the downloaded repository folder." Red; exit 1 }
}

# --- VMware --------------------------------------------------------------------------------

if (-not $DiscOnly) {
    $dirs = @("${env:ProgramFiles(x86)}\VMware\VMware Workstation", "$env:ProgramFiles\VMware\VMware Workstation")
    $reg = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\VMware, Inc.\VMware Workstation' -ErrorAction SilentlyContinue
    if ($reg -and $reg.InstallPath) { $dirs = @($reg.InstallPath.TrimEnd('\')) + $dirs }
    $vmwareDir = $dirs | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $_ 'vmrun.exe')) } | Select-Object -First 1
    if (-not $vmwareDir) { Say 'VMware Workstation Pro was not found. Install it (free for personal use) and run this again.' Red; exit 1 }
    $vmrun = Join-Path $vmwareDir 'vmrun.exe'
    $vdisk = Join-Path $vmwareDir 'vmware-vdiskmanager.exe'
    $toolsIso = Join-Path $vmwareDir 'windows.iso'
    if (-not (Test-Path -LiteralPath $toolsIso)) { Say "The VMware Tools disc ($toolsIso) is missing. Repair or reinstall VMware Workstation Pro, then run this again." Red; exit 1 }
    if (Test-Path -LiteralPath $vmx) { Say "A VM already exists in $VmFolder. Delete it in VMware (right-click it > Manage > Delete from Disk), or pass -VmFolder." Red; exit 1 }
}

# --- Windows 11 ISO ------------------------------------------------------------------------

function Find-WindowsIso {
    $places = @((Join-Path $env:USERPROFILE 'Downloads'), [Environment]::GetFolderPath('Desktop'), $PSScriptRoot, (Split-Path -Parent $PSScriptRoot)) |
        Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
    $places | ForEach-Object { Get-ChildItem -LiteralPath $_ -Filter '*.iso' -File -ErrorAction SilentlyContinue } |
        Where-Object { $_.Name -match 'Win11|Windows.?11|CLIENT.*EVAL' -and $_.Length -gt 3GB } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

if (-not $DiscOnly) {
    if (-not $IsoPath) {
        $iso = Find-WindowsIso
        if (-not $iso) {
            Say 'No Windows 11 ISO was found in Downloads, on the Desktop or next to this folder.' Yellow
            Say 'Opening Microsoft''s download page. Under "Download Windows 11 Disk Image (ISO) for x64 devices",' Yellow
            Say 'choose "Windows 11 (multi-edition ISO for x64 devices)", then "English (United States)", then "64-bit Download".' Yellow
            Say 'Let it save to Downloads. This window carries on by itself when the download finishes (Ctrl+C to stop).' Yellow
            Start-Process $isoPage
            $t = Get-Date
            while (-not $iso) {
                if (((Get-Date) - $t).TotalHours -gt 3) { Say 'Still no ISO after 3 hours. Run this again with -IsoPath <path to the ISO>.' Red; exit 1 }
                Start-Sleep -Seconds 20
                $iso = Find-WindowsIso
            }
            Start-Sleep -Seconds 15   # let the browser finish with the file
        }
        $IsoPath = $iso.FullName
    }
    if (-not (Test-Path -LiteralPath $IsoPath -PathType Leaf)) { Say "$IsoPath was not found." Red; exit 1 }
    $IsoPath = (Resolve-Path -LiteralPath $IsoPath).ProviderPath
    if ((Get-Item -LiteralPath $IsoPath).Length -lt 3GB) { Say "$IsoPath is too small to be a Windows 11 ISO." Red; exit 1 }
    Say "Windows ISO: $IsoPath"
}
if ($Edition -eq 'Auto') {
    if ($IsoPath -and ((Split-Path -Leaf $IsoPath) -match 'EVAL')) { $Edition = 'Eval' } else { $Edition = 'Pro' }
}

# --- Build disc: answer file, guest build script, seed scripts, scenario, checker -------------

if ($DiscOnly) { Say "Making the build disc in $buildDir" } else { Say "Creating the VM in $VmFolder" }
[void][IO.Directory]::CreateDirectory($buildDir)
if (-not $DiscOnly) {
    try {
        $free = (Get-PSDrive -Name ($VmFolder.Substring(0, 1))).Free
        if ($free -lt 40GB) { Say ('Only {0:N0} GB is free there. The VM grows to about 40 GB.' -f ($free / 1GB)) Yellow }
    } catch { }
}
$discDir = Join-Path $buildDir 'disc'
if (Test-Path -LiteralPath $discDir) { Remove-Item -LiteralPath $discDir -Recurse -Force }
[void][IO.Directory]::CreateDirectory($discDir)
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'vm\guest-build.ps1') -Destination $discDir
foreach ($d in 'seed', 'scenario', 'check') { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $d) -Destination $discDir -Recurse }
$config = [ordered]@{ User = $user; Password = $buildPassword; SkipUpdates = [bool]$SkipUpdates }
[IO.File]::WriteAllText((Join-Path $discDir 'cp-config.json'), ($config | ConvertTo-Json), $utf8)

$timeZone = 'Pacific Standard Time'
try { $timeZone = (Get-TimeZone).Id } catch { }
if ($Edition -eq 'Eval') {
    # The evaluation ISO holds one image (Enterprise Evaluation) and needs no key.
    $imageXml = '<InstallFrom><MetaData wcm:action="add"><Key>/IMAGE/INDEX</Key><Value>1</Value></MetaData></InstallFrom>'
    $keyXml = ''
} else {
    $imageXml = ''
    $keyXml = "<ProductKey><Key>$proKey</Key><WillShowUI>OnError</WillShowUI></ProductKey>"
}

# BIOS firmware and an MBR disk: the VM boots the install disc without "Press any key", which UEFI
# always asks for. Windows 11 setup then needs the LabConfig keys to skip its TPM and Secure Boot checks.
$unattend = @'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <settings pass="windowsPE">
    <component name="Microsoft-Windows-International-Core-WinPE" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <SetupUILanguage><UILanguage>en-US</UILanguage></SetupUILanguage>
      <InputLocale>0409:00000409</InputLocale>
      <SystemLocale>en-US</SystemLocale>
      <UILanguage>en-US</UILanguage>
      <UserLocale>en-US</UserLocale>
    </component>
    <component name="Microsoft-Windows-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add"><Order>1</Order><Path>reg.exe add "HKLM\SYSTEM\Setup\LabConfig" /v BypassTPMCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add"><Order>2</Order><Path>reg.exe add "HKLM\SYSTEM\Setup\LabConfig" /v BypassSecureBootCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add"><Order>3</Order><Path>reg.exe add "HKLM\SYSTEM\Setup\LabConfig" /v BypassRAMCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add"><Order>4</Order><Path>reg.exe add "HKLM\SYSTEM\Setup\LabConfig" /v BypassCPUCheck /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>
      </RunSynchronous>
      <DiskConfiguration>
        <Disk wcm:action="add">
          <DiskID>0</DiskID>
          <WillWipeDisk>true</WillWipeDisk>
          <CreatePartitions>
            <CreatePartition wcm:action="add"><Order>1</Order><Type>Primary</Type><Extend>true</Extend></CreatePartition>
          </CreatePartitions>
          <ModifyPartitions>
            <ModifyPartition wcm:action="add"><Order>1</Order><PartitionID>1</PartitionID><Format>NTFS</Format><Label>Windows</Label><Letter>C</Letter><Active>true</Active></ModifyPartition>
          </ModifyPartitions>
        </Disk>
      </DiskConfiguration>
      <ImageInstall>
        <OSImage>
          {{IMAGE}}
          <InstallTo><DiskID>0</DiskID><PartitionID>1</PartitionID></InstallTo>
        </OSImage>
      </ImageInstall>
      <UserData>
        {{KEY}}
        <AcceptEula>true</AcceptEula>
      </UserData>
    </component>
  </settings>
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <ComputerName>{{COMPUTER}}</ComputerName>
      <TimeZone>{{TIMEZONE}}</TimeZone>
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <InputLocale>0409:00000409</InputLocale>
      <SystemLocale>en-US</SystemLocale>
      <UILanguage>en-US</UILanguage>
      <UserLocale>en-US</UserLocale>
    </component>
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
        <HideLocalAccountScreen>true</HideLocalAccountScreen>
        <ProtectYourPC>3</ProtectYourPC>
      </OOBE>
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>{{USER}}</Name>
            <DisplayName>{{USER}}</DisplayName>
            <Group>Administrators</Group>
            <Password><Value>{{PASSWORD}}</Value><PlainText>true</PlainText></Password>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
      <AutoLogon>
        <Enabled>true</Enabled>
        <Username>{{USER}}</Username>
        <Password><Value>{{PASSWORD}}</Value><PlainText>true</PlainText></Password>
        <LogonCount>5</LogonCount>
      </AutoLogon>
      <FirstLogonCommands>
        <SynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Description>Build the CyberPatriot practice image</Description>
          <CommandLine>cmd /c for %d in (D E F G H I J K L M N O P) do @if exist %d:\guest-build.ps1 start "CyberPatriot practice build" powershell -NoProfile -ExecutionPolicy Bypass -File %d:\guest-build.ps1</CommandLine>
        </SynchronousCommand>
      </FirstLogonCommands>
    </component>
  </settings>
</unattend>
'@
$unattend = $unattend.Replace('{{IMAGE}}', $imageXml).Replace('{{KEY}}', $keyXml).Replace('{{COMPUTER}}', $computerName)
$unattend = $unattend.Replace('{{TIMEZONE}}', [Security.SecurityElement]::Escape($timeZone)).Replace('{{USER}}', $user)
$unattend = $unattend.Replace('{{PASSWORD}}', [Security.SecurityElement]::Escape($buildPassword))
[IO.File]::WriteAllText((Join-Path $discDir 'autounattend.xml'), $unattend, $utf8)

# ISO image of the disc folder, made with Windows' own IMAPI2 (nothing extra to install).
if (-not ('CypatIsoWriter' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public static class CypatIsoWriter {
    public static void Save(string path, object stream, int blockSize, int totalBlocks) {
        IStream src = (IStream)stream;
        byte[] buf = new byte[blockSize];
        IntPtr read = Marshal.AllocHGlobal(sizeof(int));
        try {
            using (FileStream dst = File.Create(path)) {
                while (totalBlocks-- > 0) {
                    src.Read(buf, blockSize, read);
                    dst.Write(buf, 0, Marshal.ReadInt32(read));
                }
            }
        } finally {
            Marshal.FreeHGlobal(read);
        }
    }
}
'@
}
$discIso = Join-Path $buildDir 'cp-build.iso'
$fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
$fsi.ChooseImageDefaultsForMediaType(13)   # DVD+RW dual layer: plenty of room
$fsi.FileSystemsToCreate = 3               # ISO 9660 + Joliet (keeps long file names)
$fsi.VolumeName = 'CPBUILD'
$fsi.Root.AddTree($discDir, $false)
$img = $fsi.CreateResultImage()
[CypatIsoWriter]::Save($discIso, $img.ImageStream, $img.BlockSize, $img.TotalBlocks)
[void][Runtime.InteropServices.Marshal]::ReleaseComObject($fsi)
Remove-Item -LiteralPath $discDir -Recurse -Force

if ($DiscOnly) {
    Say "Build disc: $discIso ($Edition edition)" Green
    exit 0
}

# --- Disk and VM settings -----------------------------------------------------------------

$disk = Join-Path $VmFolder 'disk.vmdk'
& $vdisk -c -s "${DiskGB}GB" -a lsilogic -t 0 $disk | Out-Null
if ($LASTEXITCODE) { Say "vmware-vdiskmanager could not create the disk (exit $LASTEXITCODE)." Red; exit 1 }

# Shared folders, read-only: this repository, and the hardening script if it sits next to it.
$shares = @(@{ Name = $repoShare; Path = $PSScriptRoot })
if (-not $ScriptFolder) {
    $parent = Split-Path -Parent $PSScriptRoot
    if ($parent) {
        $ScriptFolder = Get-ChildItem -LiteralPath $parent -Directory -Filter 'Cypat_windows_script*' -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
    }
}
if ($ScriptFolder) {
    if (Test-Path -LiteralPath $ScriptFolder -PathType Container) {
        $p = (Resolve-Path -LiteralPath $ScriptFolder).ProviderPath.TrimEnd('\')
        $shares += @{ Name = ((Split-Path -Leaf $p) -replace '-(main|master)$', ''); Path = $p }
    } else { Say "$ScriptFolder was not found, so only this folder is shared into the VM." Yellow }
}

$lines = @(
    '.encoding = "UTF-8"'
    'config.version = "8"'
    'virtualHW.version = "19"'
    "displayName = `"$name`""
    'guestOS = "windows9-64"'
    'firmware = "bios"'
    'bios.bootOrder = "hdd,cdrom"'
    "memsize = `"$MemoryMB`""
    "numvcpus = `"$Cpus`""
    "cpuid.coresPerSocket = `"$Cpus`""
    'pciBridge0.present = "TRUE"'
    'pciBridge4.present = "TRUE"'
    'pciBridge4.virtualDev = "pcieRootPort"'
    'pciBridge4.functions = "8"'
    'pciBridge5.present = "TRUE"'
    'pciBridge5.virtualDev = "pcieRootPort"'
    'pciBridge5.functions = "8"'
    'pciBridge6.present = "TRUE"'
    'pciBridge6.virtualDev = "pcieRootPort"'
    'pciBridge6.functions = "8"'
    'pciBridge7.present = "TRUE"'
    'pciBridge7.virtualDev = "pcieRootPort"'
    'pciBridge7.functions = "8"'
    'vmci0.present = "TRUE"'
    'hpet0.present = "TRUE"'
    'scsi0.present = "TRUE"'
    'scsi0.virtualDev = "lsisas1068"'
    'scsi0:0.present = "TRUE"'
    'scsi0:0.fileName = "disk.vmdk"'
    'sata0.present = "TRUE"'
    'sata0:0.present = "TRUE"'
    'sata0:0.deviceType = "cdrom-image"'
    "sata0:0.fileName = `"$IsoPath`""
    'sata0:1.present = "TRUE"'
    'sata0:1.deviceType = "cdrom-image"'
    "sata0:1.fileName = `"$discIso`""
    'sata0:2.present = "TRUE"'
    'sata0:2.deviceType = "cdrom-image"'
    "sata0:2.fileName = `"$toolsIso`""
    'ethernet0.present = "TRUE"'
    'ethernet0.connectionType = "nat"'
    'ethernet0.virtualDev = "e1000e"'
    'ethernet0.addressType = "generated"'
    'usb.present = "TRUE"'
    'ehci.present = "TRUE"'
    'sound.present = "FALSE"'
    'floppy0.present = "FALSE"'
    'tools.syncTime = "TRUE"'
    'tools.upgrade.policy = "manual"'
    'isolation.tools.copy.disable = "FALSE"'
    'isolation.tools.paste.disable = "FALSE"'
    'isolation.tools.dnd.disable = "FALSE"'
    'isolation.tools.hgfs.disable = "FALSE"'
    "sharedFolder.maxNum = `"$($shares.Count)`""
)
for ($i = 0; $i -lt $shares.Count; $i++) {
    $lines += @(
        "sharedFolder$i.present = `"TRUE`""
        "sharedFolder$i.enabled = `"TRUE`""
        "sharedFolder$i.readAccess = `"TRUE`""
        "sharedFolder$i.writeAccess = `"FALSE`""
        "sharedFolder$i.hostPath = `"$($shares[$i].Path)`""
        "sharedFolder$i.guestName = `"$($shares[$i].Name)`""
        "sharedFolder$i.expiration = `"never`""
    )
}
[IO.File]::WriteAllLines($vmx, [string[]]$lines, $utf8)

$sharedList = $shares | ForEach-Object { "  \\vmware-host\Shared Folders\$($_.Name)  =  $($_.Path)" }
$info = @(
    $name
    "Built $(Get-Date -Format 'yyyy-MM-dd HH:mm') from $(Split-Path -Leaf $IsoPath) (Windows 11 $Edition)"
    ''
    "Sign in as $user. Its password is blank once the image is seeded (that is one of the planted"
    "problems). If the seed did not get that far, the password is $buildPassword."
    ''
    "Revert to the snapshot `"$snapshotName`" before every test run."
    'Shared into the VM (read-only):'
) + $sharedList + @(
    ''
    'Score a run inside the VM, in an admin PowerShell window:'
    "  powershell -ExecutionPolicy Bypass -File `"\\vmware-host\Shared Folders\$repoShare\check\check.ps1`""
)
[IO.File]::WriteAllLines($infoFile, [string[]]$info, $utf8)

# --- Install and build ---------------------------------------------------------------------

function Get-GuestVar([string]$Var) {
    $ErrorActionPreference = 'Continue'
    $v = & $vmrun -T ws readVariable $vmx guestVar $Var
    if ($LASTEXITCODE -or "$v" -match '^Error') { return '' }
    return "$v".Trim()
}

function Test-VmRunning {
    $ErrorActionPreference = 'Continue'
    $tail = "\$(Split-Path -Leaf $VmFolder)\$name.vmx"
    return [bool](& $vmrun -T ws list | Where-Object { "$_".Trim().EndsWith($tail, [StringComparison]::OrdinalIgnoreCase) })
}

function Show-State([string]$State, [int]$Minutes) {
    $t = '[{0,3} min]' -f $Minutes
    switch -Wildcard ($State) {
        ''           { Say "$t Installing Windows 11 (15 to 30 minutes; the VM restarts a few times)" }
        'tools'      { Say "$t Windows is installed; VMware Tools installed" }
        'tamper'     {
            Say "$t ACTION NEEDED in the VM window: turn off Tamper Protection." Yellow
            Say '          Windows Security is open there on "Virus & threat protection settings".' Yellow
            Say '          Switch Tamper Protection to Off and click Yes. The build carries on by itself.' Yellow
        }
        'restarting' { Say "$t Restarting" }
        'updates*'   { Say "$t Installing Windows updates, round $($State -replace '\D', '') (a round can take 15 to 40 minutes)" }
        'seeding*'   {
            $what = $State -replace '^seeding:?\s*', ''
            if ($what) { $what = " ($what)" }
            Say "$t Planting the vulnerabilities$what"
        }
        'baseline'   { Say "$t Recording the baseline (check.ps1 -Baseline)" }
        'built'      { Say "$t Built" Green }
        default      { Say "$t $State" }
    }
}

Say 'Starting the VM. Windows installs by itself; you only step in once, to turn off Tamper Protection.'
& $vmrun -T ws start $vmx gui | Out-Null
if ($LASTEXITCODE) {
    Say 'vmrun could not start the VM. Open the .vmx in VMware Workstation and power it on: it builds by itself.' Red
    Say "When it shuts itself down at the end, remove its CD/DVD drives and take a snapshot named `"$snapshotName`"." Red
    exit 1
}

Say 'Waiting for the build (Ctrl+C stops waiting; the VM keeps building).'
$start = Get-Date
$lastState = $null
$lastNote = Get-Date
$tamperSince = $null
$tamperTotal = [TimeSpan]::Zero
$offNoted = $false
while ($true) {
    Start-Sleep -Seconds 30
    $state = Get-GuestVar 'cpstate'
    $minutes = [int]((Get-Date) - $start).TotalMinutes
    if ($state -ne $lastState) {
        if ($tamperSince) { $tamperTotal += (Get-Date) - $tamperSince; $tamperSince = $null }
        if ($state -eq 'tamper') { $tamperSince = Get-Date }
        Show-State $state $minutes
        $lastState = $state
        $lastNote = Get-Date
    } elseif (((Get-Date) - $lastNote).TotalMinutes -ge 10) {
        if ($state -eq 'tamper') { Show-State $state $minutes }
        elseif ($state -eq '' -and $minutes -ge 60) { Say "[$minutes min] No word from the VM yet. If Windows Setup shows an error or a question in the VM window, see the guide's troubleshooting section." Yellow }
        else { Write-Host ('[{0,3} min]   still working' -f $minutes) }
        $lastNote = Get-Date
    }
    if ($state -eq 'built') { break }
    if ($state -like 'failed*') {
        Say "The build stopped inside the VM: $($state -replace '^failed:\s*', '')" Red
        Say 'The PowerShell window in the VM and C:\CypatBuild\build.log there say more.' Red
        exit 1
    }
    if (-not (Test-VmRunning)) {
        if (-not $offNoted) { Say 'The VM is powered off but the build has not finished. Power it on in VMware: the build carries on, and this window keeps waiting.' Yellow; $offNoted = $true }
    } else { $offNoted = $false }
    $busy = ((Get-Date) - $start) - $tamperTotal
    if ($tamperSince) { $busy -= (Get-Date) - $tamperSince }
    if ($busy.TotalMinutes -gt 360) {
        Say 'Still not finished after 6 hours. Look at the VM window. When it is done it shuts itself down;' Red
        Say "then remove its CD/DVD drives and take a snapshot named `"$snapshotName`"." Red
        exit 1
    }
}

$preFixed = Get-GuestVar 'cpprefixed'
$seedResult = Get-GuestVar 'cpseed'
Say 'Waiting for the VM to shut itself down...'
$t = Get-Date
$softSent = $false
$hardSent = $false
while (Test-VmRunning) {
    $waited = ((Get-Date) - $t).TotalMinutes
    if ($waited -gt 10 -and -not $softSent) { & $vmrun -T ws stop $vmx soft | Out-Null; $softSent = $true }
    if ($waited -gt 15 -and -not $hardSent) { & $vmrun -T ws stop $vmx hard | Out-Null; $hardSent = $true }
    Start-Sleep -Seconds 5
}
Start-Sleep -Seconds 5

# Take out the discs: the build disc holds the seed scripts, and the others are not needed now.
$cfg = @([IO.File]::ReadAllLines($vmx) | Where-Object { $_ -notmatch '^\s*sata0:[0-2]\.' })
$cfg += @(
    'sata0:0.present = "TRUE"'
    'sata0:0.deviceType = "cdrom-raw"'
    'sata0:0.fileName = "auto detect"'
    'sata0:0.autodetect = "TRUE"'
    'sata0:0.startConnected = "FALSE"'
)
[IO.File]::WriteAllLines($vmx, [string[]]$cfg, $utf8)
Remove-Item -LiteralPath $buildDir -Recurse -Force -ErrorAction SilentlyContinue

# Name the items the seed did not plant (check.ps1 skips them when scoring).
$names = @{}
Select-String -LiteralPath (Join-Path $PSScriptRoot 'check\check.ps1') -Pattern "^Check\s+'([^']+)'\s+'[^']+'\s+'([^']+)'" |
    ForEach-Object { $names[$_.Matches[0].Groups[1].Value] = $_.Matches[0].Groups[2].Value }
$missed = @("$preFixed" -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '-' })
$report = @('')
if ($seedResult -and $seedResult -ne '-') { $report += "Seed scripts: $seedResult" }
if ($missed.Count) {
    $report += "The seed did not plant $($missed.Count) item(s); check.ps1 skips them when scoring:"
    $report += $missed | ForEach-Object { "  $_  $($names[$_])" }
} else {
    $report += 'Baseline: every scored item was planted.'
}
[IO.File]::AppendAllText($infoFile, (($report -join "`r`n") + "`r`n"), $utf8)

& $vmrun -T ws snapshot $vmx $snapshotName | Out-Null
if ($LASTEXITCODE) { Say "Could not take the snapshot. Take it in VMware (VM > Snapshot > Take Snapshot) and name it `"$snapshotName`"." Yellow }
else { Say "Snapshot `"$snapshotName`" taken." Green }
$report | Where-Object { $_ } | ForEach-Object { Say $_ Yellow }

& $vmrun -T ws start $vmx gui | Out-Null
Say ''
Say ('Done in {0:N0} minutes. The VM is starting; sign in as {1} (blank password).' -f ((Get-Date) - $start).TotalMinutes, $user) Green
Say "Each test run: revert to `"$snapshotName`", run your hardening script, restart, then score it with" Green
Say "  powershell -ExecutionPolicy Bypass -File `"\\vmware-host\Shared Folders\$repoShare\check\check.ps1`"" Green
Say "Details: $infoFile" Green
