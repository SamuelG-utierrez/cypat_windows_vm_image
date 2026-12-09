<#
  build-iso.ps1
  Rebuilds autounattend.iso from autounattend.xml and the cypat folder.
  Run it on your Windows PC after editing either of them:

      powershell -ExecutionPolicy Bypass -File .\build-iso.ps1

  Uses Windows' built-in IMAPI2 image writer, so nothing extra needs
  installing. The autounattend.iso in the repo is already built; you only
  need this if you change something.
#>
$ErrorActionPreference = 'Stop'
$here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$out   = Join-Path $here 'autounattend.iso'
$stage = Join-Path $env:TEMP "cypat-unattend-$(Get-Random)"

# Stage only the files that belong on the disc.
New-Item $stage -ItemType Directory | Out-Null
Copy-Item (Join-Path $here 'autounattend.xml') $stage
Copy-Item (Join-Path $here 'cypat') $stage -Recurse

# Small helper to copy IMAPI2's COM stream into a file.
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

try {
    $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $fsi.ChooseImageDefaultsForMediaType(13)   # DVD+RW dual layer: plenty of room
    $fsi.FileSystemsToCreate = 3               # ISO9660 + Joliet (keeps long file names)
    $fsi.VolumeName = 'CYPAT_UNATTEND'
    $fsi.Root.AddTree($stage, $false)
    $img = $fsi.CreateResultImage()
    [CypatIsoWriter]::Save($out, $img.ImageStream, $img.BlockSize, $img.TotalBlocks)
    Write-Host "Wrote $out"
} finally {
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
}
