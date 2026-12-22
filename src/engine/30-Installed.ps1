# What's installed. The registry finds the app; the exe on disk decides its architecture and version.
# Registry location and install path say nothing reliable about architecture (some native ARM64
# MSIs register under WOW6432Node and install into Program Files (x86)).

function Get-ImUninstallEntries {
  # Both registry views, opened explicitly so an emulated x86 host isn't redirected.
  $seen = @{}
  foreach ($view in 'Registry64', 'Registry32') {
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', $view)
    try {
      $k = $base.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
      if (-not $k) { continue }
      foreach ($n in $k.GetSubKeyNames()) {
        $s = $k.OpenSubKey($n); if (-not $s) { continue }
        try {
          $dn = $s.GetValue('DisplayName'); if (-not $dn) { continue }
          $id = "$n|$dn"; if ($seen[$id]) { continue }; $seen[$id] = $true
          [pscustomobject]@{
            KeyName              = $n
            View                 = $view
            DisplayName          = [string]$dn
            DisplayVersion       = [string]$s.GetValue('DisplayVersion')
            InstallLocation      = [string]$s.GetValue('InstallLocation')
            DisplayIcon          = [string]$s.GetValue('DisplayIcon')
            UninstallString      = [string]$s.GetValue('UninstallString')
            QuietUninstallString = [string]$s.GetValue('QuietUninstallString')
            WindowsInstaller     = [int]($s.GetValue('WindowsInstaller', 0))
            SystemComponent      = [int]($s.GetValue('SystemComponent', 0))
          }
        } finally { $s.Close() }
      }
      $k.Close()
    } finally { $base.Close() }
  }
}

function Get-ImInstallDir {
  param($Entry)
  if ($Entry.InstallLocation) { return $Entry.InstallLocation.Trim('"').TrimEnd('\') }
  if ($Entry.DisplayIcon) {
    $icon = ($Entry.DisplayIcon -replace ',\s*-?\d+$', '').Trim('"')
    if ($icon -match '\.exe$') { return Split-Path $icon }
  }
  if ($Entry.UninstallString -and $Entry.UninstallString -notmatch 'msiexec') {
    return Split-Path (Split-ImCommandLine $Entry.UninstallString).Exe
  }
}

function Get-ImInstalledApp {
  # Returns: Present, Entry, InstallDir, Exe, Arch ('arm64'/'x64'/'x86'/$null), Version.
  param([hashtable]$Label)
  $d = $Label.Detect
  $entry = Get-ImUninstallEntries |
    Where-Object { $_.DisplayName -match $d.DisplayName -and -not ($d.Exclude -and $_.DisplayName -match $d.Exclude) } |
    Sort-Object SystemComponent | Select-Object -First 1
  $dir = if ($entry) { Get-ImInstallDir $entry }
  $exe = $null
  foreach ($p in @($d.Exe)) {
    $x = Expand-ImPath $p $dir
    if (-not $x) { continue }
    if ($x -match '[*?]') {
      # Wildcards (e.g. a version in the folder name): take the newest match.
      $x = Get-ChildItem -Path $x -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
    if ($x -and (Test-Path -LiteralPath $x)) { $exe = $x; break }
  }
  $field = if ($d.VersionField) { $d.VersionField } else { 'ProductVersion' }
  [pscustomobject]@{
    Present    = [bool]$entry
    Entry      = $entry
    InstallDir = $dir
    Exe        = $exe
    Arch       = $(if ($exe) { Get-ImPEMachine $exe })
    Version    = $(if (-not $exe) { $null } elseif ($field -eq 'DisplayVersion') { ConvertTo-ImVersion $entry.DisplayVersion } else { Get-ImFileVersion $exe $field })
  }
}
