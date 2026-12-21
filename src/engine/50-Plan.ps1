# Decide what to do. Pure: no I/O, so tests can feed it any state.

function Get-ImPlan {
  # Installed: Present, Arch, Version (as from Get-ImInstalledApp).
  # TargetArch: the best build the source offers (not necessarily the CPU's own: some apps have no ARM64 build).
  # Preference: device's arch order, best first.
  # Returns Action and Text. Actions:
  #   NotInstalled  nothing to do (exit 0)
  #   UpToDate      nothing to do (exit 0)
  #   KeepBetter    installed build is a better fit than the source offers; leave it (exit 0)
  #   Install, Reinstall, Repair, Update, Swap   change something
  param($Installed, [string]$TargetArch, [version]$Latest, [string]$LatestText,
        [string[]]$Preference, [bool]$Pending, [bool]$InstallIfMissing)
  $t = "$TargetArch $LatestText"
  if (-not $Installed.Present) {
    if ($Pending)          { return @{ Action = 'Reinstall';    Text = "reinstall $t (an earlier swap removed the app and didn't finish)" } }
    if ($InstallIfMissing) { return @{ Action = 'Install';      Text = "install $t" } }
    return                        @{ Action = 'NotInstalled'; Text = 'not installed; nothing to do' }
  }
  if (-not $Installed.Version) { return @{ Action = 'Repair'; Text = "repair: install $t over the broken install (exe missing or unreadable)" } }
  $have = [array]::IndexOf($Preference, [string]$Installed.Arch)
  $want = [array]::IndexOf($Preference, $TargetArch)
  if ($have -ge 0 -and $have -lt $want) {
    $note = if ($Installed.Version -lt $Latest) { ' It is older than the latest, but the source has no ' + $Installed.Arch + ' build to update it with.' } else { '' }
    return @{ Action = 'KeepBetter'; Text = "keep the installed $($Installed.Arch) build; the source offers only $TargetArch$note" }
  }
  if ($Installed.Arch -ne $TargetArch) {
    $from = if ($Installed.Arch) { $Installed.Arch } else { 'unknown-architecture' }
    return @{ Action = 'Swap'; Text = "replace the $from build with $t (uninstall first)" }
  }
  if ($Installed.Version -ge $Latest) { return @{ Action = 'UpToDate'; Text = 'up to date; nothing to do' } }
  return @{ Action = 'Update'; Text = "update $($Installed.Version) to $t" }
}
