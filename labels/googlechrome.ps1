# Google Chrome, Stable channel, enterprise MSI (machine-wide), straight from Google.
# Version: Google's VersionHistory API, the newest Stable release rolled out to at least half of
# users. The MSI URL carries no version, so the engine also reads the downloaded MSI's own
# ProductVersion and judges the result against what Google actually served.
@{
  Name          = 'Google Chrome'
  Processes     = @('chrome')
  Architectures = @('arm64', 'x64', 'x86')
  Detect        = @{
    DisplayName  = '^Google Chrome$'
    Exe          = @('{InstallDir}\chrome.exe',
                     '{ProgramFiles}\Google\Chrome\Application\chrome.exe',
                     '{ProgramFilesX86}\Google\Chrome\Application\chrome.exe')
    VersionField = 'ProductVersion'
  }
  Installer     = @{ Type = 'msi'; TrustServedVersion = $true }
  # Used only when Chrome's entry isn't the MSI one (setup.exe --uninstall --system-level).
  Uninstall     = @{ UseUninstallString = $true; Args = '--force-uninstall' }
  Publisher     = 'O=Google LLC'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $platform = @{ arm64 = 'win_arm64'; x64 = 'win64'; x86 = 'win' }[$Arch]
      $file     = @{ arm64 = 'googlechromestandaloneenterprise_arm64.msi'; x64 = 'googlechromestandaloneenterprise64.msi'; x86 = 'googlechromestandaloneenterprise.msi' }[$Arch]
      $r = Invoke-RestMethod -Uri "https://versionhistory.googleapis.com/v1/chrome/platforms/$platform/channels/stable/versions/all/releases?filter=endtime=none" -UseBasicParsing
      $v = @($r.releases | ForEach-Object { $_ } | Where-Object { [double]$_.fraction -ge 0.5 } |
             Sort-Object { ConvertTo-ImVersion $_.version } -Descending)[0].version
      if (-not $v) { return $null }
      @{ Version = $v; Url = "https://dl.google.com/dl/chrome/install/$file" }
    }
  }
}
