# RingCentral desktop app, machine-wide MSI, straight from RingCentral. x64 and ARM64 only.
# Version: the app's own update feed (latest.yml). The versioned MSIs sit beside it.
# Note: the ARM64 MSI registers under WOW6432Node and installs into Program Files (x86), but the
# exe is native ARM64; Installomatic judges by the exe, so that's fine.
@{
  Name          = 'RingCentral'
  Processes     = @('RingCentral')
  Architectures = @('arm64', 'x64')
  Detect        = @{
    DisplayName  = '^RingCentral$'
    Exe          = @('{InstallDir}\RingCentral.exe', '{ProgramFiles}\RingCentral\RingCentral.exe', '{ProgramFilesX86}\RingCentral\RingCentral.exe')
    VersionField = 'ProductVersion'
  }
  Installer     = @{ Type = 'msi' }
  Publisher     = 'O="?RingCentral, Inc\.'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $yml = Invoke-RestMethod -Uri 'https://app.ringcentral.com/download/latest.yml' -UseBasicParsing
      if ([string]$yml -notmatch '(?m)^version:\s*([0-9.]+)\s*$') { return $null }
      $v = $Matches[1]
      @{ Version = $v; Url = "https://app.ringcentral.com/download/RingCentral-$v-$Arch.msi" }
    }
  }
}
