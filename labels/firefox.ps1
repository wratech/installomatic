# Mozilla Firefox, release channel, machine-wide. ESR and per-user installs are left alone.
# Vendor source: Mozilla's own version feed and CDN, so the label works the day Mozilla ships.
# Keeps the installed locale (from the uninstall entry's name); new installs get en-US.
@{
  Name          = 'Firefox'
  Processes     = @('firefox')
  Architectures = @('arm64', 'x64', 'x86')
  Detect        = @{
    DisplayName  = '^Mozilla Firefox \('            # "Mozilla Firefox (AArch64 en-US)", "(x64 en-US)", "(x86 en-US)"
    Exclude      = 'ESR'
    Exe          = @('{InstallDir}\firefox.exe')
    VersionField = 'ProductVersion'
  }
  Installer     = @{ Type = 'nsis'; Args = '/PreventRebootRequired=true' }
  Uninstall     = @{ Command = '{InstallDir}\uninstall\helper.exe'; Args = '/S' }
  Publisher     = 'O=Mozilla Corporation'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $os = @{ arm64 = 'win64-aarch64'; x64 = 'win64'; x86 = 'win32' }[$Arch]
      $v = (Invoke-RestMethod -Uri 'https://product-details.mozilla.org/1.0/firefox_versions.json' -UseBasicParsing).LATEST_FIREFOX_VERSION
      $loc = 'en-US'
      if ($Installed -and $Installed.Entry -and $Installed.Entry.DisplayName -match '\(\S+ ([A-Za-z]{2,3}(-[A-Za-z]{2,})?)\)$') { $loc = $Matches[1] }
      @{ Version = $v; Url = "https://download-installer.cdn.mozilla.net/pub/firefox/releases/$v/$os/$loc/Firefox%20Setup%20$v.exe" }
    }
  }
}
