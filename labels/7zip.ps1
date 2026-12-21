# 7-Zip, from 7-Zip's own GitHub releases (ip7z/7zip). The .exe installers are the only ones with an
# arm64 build (no arm64 MSI), and they are NOT Authenticode-signed, so this label checks the
# download against the SHA256 digest GitHub lists for the release asset. That is weaker than a
# signature: the hash comes from the same place as the file.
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
    Type   = 'github'
    Repo   = 'ip7z/7zip'
    Assets = @{ arm64 = '^7z\d+-arm64\.exe$'; x64 = '^7z\d+-x64\.exe$'; x86 = '^7z\d+\.exe$' }   # leaves out 7zr.exe and the 32-bit 'arm' build
  }
}
