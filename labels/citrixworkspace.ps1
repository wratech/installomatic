# Citrix Workspace app, machine-wide, straight from Citrix.
# Version: Citrix's own auto-update catalog, "Current" stream, i.e. the release Citrix itself is
# rolling out (it trails the newest release on the download page by design; a newer installed
# build counts as up to date). ARM64 and x64 use the versioned full installers on the same host;
# x86 uses the catalog's own installer, which the catalog lists a SHA256 for.
# The ARM64 installer won't install over the emulated build, so a wrong-architecture install is
# uninstalled first (Installomatic's swap does that).
@{
  Name          = 'Citrix Workspace'
  Processes     = @('SelfService', 'Receiver', 'wfica32', 'wfica', 'concentr', 'redirector')
  Architectures = @('arm64', 'x64', 'x86')
  Detect        = @{
    DisplayName  = '^Citrix Workspace \d'
    Exclude      = 'Inside|Plugin|Add-in'
    # The first two are the MSI's own defaults; the rest cover a setup that puts it in the entry's folder.
    Exe          = @('{ProgramFiles}\Citrix\ICA Client\wfica32.exe', '{ProgramFilesX86}\Citrix\ICA Client\wfica32.exe',
                     '{InstallDir}\ICA Client\wfica32.exe', '{InstallDir}\wfica32.exe',
                     '{ProgramFiles}\Citrix\Citrix Workspace *\ICA Client\wfica32.exe',
                     '{ProgramFiles}\Citrix\Citrix Workspace *\wfica32.exe')
    # The exes carry their own component versions (wfica32.exe 26.3.20.5 in package 26.3.20.31), so
    # compare the entry's version, as Citrix's own catalog does. The exe still decides the architecture.
    VersionField = 'DisplayVersion'
  }
  Installer     = @{ Type = 'exe'; Args = '/silent /noreboot /AutoUpdateCheck=auto /EnableCEIP=false' }
  # The entry's UninstallString is TrolleyExpress.exe /uninstall /cleanup.
  Uninstall     = @{ UseUninstallString = $true; Args = '/silent /noreboot' }
  Publisher     = 'O="?(Citrix Systems|Cloud Software Group)'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $base = 'https://downloadplugins.citrix.com'
      [xml]$cat = (Invoke-WebRequest -Uri "$base/ReceiverUpdates/Prod/catalog_win.xml" -UseBasicParsing).Content
      $cur = @($cat.Catalog.Installers.Installer | Where-Object { $_.Stream -eq 'Current' })[0]
      if (-not $cur) { return $null }
      $v = [string]$cur.Version
      switch ($Arch) {
        'arm64' { @{ Version = $v; Url = "$base/Windows/FullInstaller/CitrixWorkspaceFullInstaller_ARM64_$v.exe" } }
        'x64'   { @{ Version = $v; Url = "$base/Windows/FullInstaller/CitrixWorkspaceFullInstaller_x64_$v.exe" } }
        'x86'   { @{ Version = $v; Url = "$base/ReceiverUpdates/Prod$($cur.DownloadURL)"; Sha256 = [string]$cur.Hash } }
      }
    }
  }
}
