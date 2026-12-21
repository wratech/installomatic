# Adobe Acrobat (the unified Reader/Acrobat app), machine-wide, straight from Adobe, English (US).
# ARM64 devices: Adobe supports ONLY the 32-bit (x86) build, run in emulation (Adobe help article
# "ARM processor support | Adobe Acrobat and Acrobat Reader on Windows"). Adobe ships no native ARM64
# enterprise build, and its 64-bit installer is an x64-only package. So on ARM64 this label installs
# 32-bit, and swaps an x64 install back to 32-bit. x64 devices get the 64-bit build.
# Version: Adobe's own Reader products API. Updates install the full installer over the old one.
@{
  Name          = 'Adobe Acrobat'
  Processes     = @('Acrobat', 'AcroRd32', 'AcroCEF', 'RdrCEF')
  Architectures = @('x64', 'x86')
  DeviceArchitectures = @{ arm64 = @('x86') }     # Adobe: only 32-bit is supported on ARM64
  Detect        = @{
    DisplayName  = '^Adobe Acrobat( \(64-bit\))?$|^Adobe Acrobat (Reader|DC)'
    Exe          = @('{InstallDir}\Acrobat\Acrobat.exe', '{InstallDir}\Reader\AcroRd32.exe',
                     '{ProgramFiles}\Adobe\Acrobat DC\Acrobat\Acrobat.exe',
                     '{ProgramFilesX86}\Adobe\Acrobat DC\Acrobat\Acrobat.exe',
                     '{ProgramFilesX86}\Adobe\Acrobat Reader DC\Reader\AcroRd32.exe')
    VersionField = 'ProductVersion'
  }
  Installer     = @{ Type = 'exe'; Args = '/sAll /rs /msi EULA_ACCEPT=YES DISABLEDESKTOPSHORTCUT=1' }
  Publisher     = 'O=Adobe Inc\.'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $r = Invoke-RestMethod -Uri 'https://rdc.adobe.io/reader/products?lang=en&site=enterprise&os=Windows%2011&api_key=dc-get-adobereader-cdn' -UseBasicParsing
      $v = [string]@($r.products.reader)[0].version          # e.g. 26.003.22210
      if (-not $v) { return $null }
      $n = $v.Replace('.', '')
      switch ($Arch) {
        'x64' { @{ Version = $v; Url = "https://ardownload2.adobe.com/pub/adobe/acrobat/win/AcrobatDC/$n/AcroRdrDCx64${n}_en_US.exe" } }
        'x86' { @{ Version = $v; Url = "https://ardownload2.adobe.com/pub/adobe/reader/win/AcrobatDC/$n/AcroRdrDC${n}_en_US.exe" } }
      }
    }
  }
}
