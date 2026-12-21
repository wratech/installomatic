# 7-Zip. The .exe installers are the only ones with an arm64 build (no arm64 MSI), and they are
# NOT Authenticode-signed, so this label checks the download against the SHA256 that Evergreen
# reports. That is weaker than a signature: the hash comes from the same place as the URL.
@{
  Name          = '7-Zip'
  Processes     = @('7zFM', '7zG')
  Architectures = @('arm64', 'x64', 'x86')
  Detect        = @{
    DisplayName  = '^7-Zip'
    Exe          = @('{InstallDir}\7z.exe', '{ProgramFiles}\7-Zip\7z.exe')
    VersionField = 'ProductVersion'
  }
  Installer     = @{ Type = 'nsis' }
  Uninstall     = @{ Command = '{InstallDir}\Uninstall.exe'; Args = '/S' }
  Verify        = 'sha256'
  Source        = @{
    Type     = 'evergreen'
    App      = '7zip'
    Filter   = @{ Type = 'exe' }
    UriMatch = '^https://github\.com/ip7z/7zip/releases/download/[^/]+/7z\d+(-x64|-arm64)?\.exe$'   # 7-Zip's own releases only; leaves out 7zr.exe and the 32-bit 'arm' build
  }
}
