# Zoom Workplace (desktop client), machine-wide MSI, straight from Zoom.
# Version: Zoom's own download API, which lists the x64, ARM64 and 32-bit builds separately
# (the 32-bit build can be a release line behind). Download URLs carry the version.
@{
  Name          = 'Zoom Workplace'
  Processes     = @('Zoom')
  Architectures = @('arm64', 'x64', 'x86')
  Detect        = @{
    DisplayName  = '^Zoom( Workplace)?( \((64-bit|32-bit|ARM64)\))?$'
    Exclude      = 'VDI|Plugin|Rooms|Outlook|Notes'
    Exe          = @('{InstallDir}\bin\Zoom.exe', '{ProgramFiles}\Zoom\bin\Zoom.exe', '{ProgramFilesX86}\Zoom\bin\Zoom.exe')
    VersionField = 'FileParts'          # Zoom's version text is like "7.2.5 (51704)"
  }
  Installer     = @{ Type = 'msi'; Args = 'ZoomAutoUpdate=1' }
  Publisher     = 'O="?Zoom (Video )?Communications'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $r = (Invoke-RestMethod -Uri 'https://zoom.us/rest/download?os=win' -UseBasicParsing).result.downloadVO
      switch ($Arch) {
        'arm64' { $v = $r.zoomArm64.version; $path = 'arm64/' }
        'x64'   { $v = $r.zoomX64.version;   $path = 'x64/' }
        'x86'   { $v = $r.zoom.version;      $path = '' }
      }
      if (-not $v) { return $null }
      @{ Version = $v; Url = "https://cdn.zoom.us/prod/$v/${path}ZoomInstallerFull.msi" }
    }
  }
}
