# Citrix Workspace app, machine-wide, straight from Citrix.
# Version: Citrix's own auto-update catalog, "Current" stream, i.e. the release Citrix itself is
# rolling out (it trails the newest release on the download page by design; a newer installed
# build counts as up to date). ARM64 and x64 use the versioned full installers on the same host;
# x86 uses the catalog's own installer, which the catalog lists a SHA256 for.
# ARM64: Citrix supports its native build in production from 2607; 2603 is an evaluation-only preview.
# https://docs.citrix.com/us/en/citrix-workspace-app-for-windows/2610/citrix-workspace-app-arm64-faq.html
@{
  Name          = 'Citrix Workspace'
  # An open session only. Receiver, concentr, redirector and others start at every sign-in, so
  # counting them would skip every update.
  Processes     = @('wfica32', 'CDViewer')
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
  # The entry's UninstallString is bootstrapperhelper.exe /uninstall /cleanup.
  Uninstall     = @{ UseUninstallString = $true; Args = '/silent /noreboot' }
  Block         = {
    param($Action, $Installed, $Target)
    if ($Action -eq 'Swap' -and $Target -eq 'arm64') {
      'To move to its ARM64 build, Citrix requires uninstall, restart, then install, and Installomatic does not restart devices. By hand: uninstall Citrix, restart, then run this with -InstallIfMissing.'
    } elseif ($Action -eq 'Swap') {
      # https://docs.citrix.com/us/en/citrix-workspace-app-for-windows/2610/transition-to-64-bit-faq.html
      'Citrix moves 32-bit installs to 64-bit in place, with its own installer or auto-update. Installomatic would uninstall first, so it leaves this to Citrix.'
    } elseif ($Action -eq 'Update' -and $Installed.Arch -eq 'arm64' -and $Installed.Version -lt [version]'26.7') {
      'This is the ARM64 preview (2603). Citrix lists upgrades as supported only between production ARM64 builds. Uninstall Citrix, restart, then run this with -InstallIfMissing.'
    }
  }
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
      # Until the Current stream reaches a production ARM64 release, use 2610 from the same host.
      if ($Arch -eq 'arm64' -and [version]$v -lt [version]'26.7') { $v = '26.10.0.31' }
      switch ($Arch) {
        'arm64' { @{ Version = $v; Url = "$base/Windows/FullInstaller/CitrixWorkspaceFullInstaller_ARM64_$v.exe" } }
        'x64'   { @{ Version = $v; Url = "$base/Windows/FullInstaller/CitrixWorkspaceFullInstaller_x64_$v.exe" } }
        'x86'   { @{ Version = $v; Url = "$base/ReceiverUpdates/Prod$($cur.DownloadURL)"; Sha256 = [string]$cur.Hash } }
      }
    }
  }
}
