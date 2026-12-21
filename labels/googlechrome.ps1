# Google Chrome, Stable channel, enterprise MSI (machine-wide). Evergreen lists arm64, x64 and x86 MSIs.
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
  Installer     = @{ Type = 'msi' }
  # Chrome's own entry is not the MSI one; its UninstallString is setup.exe --uninstall --system-level.
  Uninstall     = @{ UseUninstallString = $true; Args = '--force-uninstall' }
  Publisher     = 'O=Google LLC'
  Source        = @{
    Type     = 'evergreen'
    App      = 'GoogleChrome'
    Filter   = @{ Channel = 'Stable'; Type = 'msi' }
  }
}
