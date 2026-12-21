# Adobe Acrobat (the unified Reader/Acrobat app), machine-wide, straight from Adobe, English (US).
# Adobe ships NO native ARM64 build for enterprise deployment (checked 2026-12: the 64-bit
# installer's MSI is an x64 package). On ARM64 devices this label installs the x64 build, which runs
# under Windows' x64 emulation and replaces the 32-bit build (32-bit is uninstalled first).
# Version: Adobe's own Reader products API. Updates install the full installer over the old one.
@{
  Name          = 'Adobe Acrobat'
  Processes     = @('Acrobat', 'AcroRd32', 'AcroCEF', 'RdrCEF')
  Architectures = @('x64', 'x86')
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
