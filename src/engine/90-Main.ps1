# The run. Writes progress with Write-Output and leaves the exit code in $script:ImExitCode.

function Test-ImLabel {
  param([string]$Name, [hashtable]$L)
  foreach ($f in 'Name', 'Detect', 'Installer', 'Source') { if (-not $L[$f]) { throw "Label '$Name' has no $f." } }
  if (-not $L.Detect.DisplayName -or -not $L.Detect.Exe) { throw "Label '$Name': Detect needs DisplayName and Exe." }
  if (-not $L.Publisher -and $L.Verify -ne 'sha256') { throw "Label '$Name' needs Publisher (signature check) or Verify = 'sha256'." }
}

function Write-ImMissingApp {
  param([hashtable]$L)
  Write-Output "THIS DEVICE MAY HAVE NO $($L.Name.ToUpper()) NOW (the old build was uninstalled). The next run reinstalls it even without -InstallIfMissing, but a deployment that targets only devices that have the app won't pick it up."
}

function Invoke-Installomatic {
  param([string]$LabelName, [bool]$ReportOnly, [bool]$InstallIfMissing, [bool]$CloseRunning)
  $script:ImExitCode = 1
  if (-not $LabelName) { Write-Output 'No label given. Use -Label <name> (or set $DefaultLabel). -ListLabels lists them.'; return }
  $L = $script:ImLabels[$LabelName]
  if (-not $L) { Write-Output "Unknown label '$LabelName'. Known: $(($script:ImLabels.Keys | Sort-Object) -join ', ')"; return }
  Test-ImLabel $LabelName $L

  # 1. This device, and the best build order for it.
  $device = Get-ImDeviceArch
  $pref = Get-ImArchPreference $device $L.Architectures $L.DeviceArchitectures
  if (-not $pref) { Write-Output "$($L.Name) has no build this $device device can run."; return }

  # 2. What's installed. A swap marker means an earlier run uninstalled and didn't finish.
  $inst = Get-ImInstalledApp $L
  $marker = Join-Path $env:ProgramData "Installomatic\$LabelName.swap-pending"
  $pending = Test-Path -LiteralPath $marker
  $haveText = if (-not $inst.Present) { 'not installed' }
              elseif (-not $inst.Version) { "$($inst.Entry.DisplayName), but its exe is missing or unreadable (dir '$($inst.InstallDir)')" }
              else { "$($inst.Version) ($($inst.Arch))" }
  if (-not $inst.Present -and -not $InstallIfMissing -and -not $pending) {
    Write-Output "$($L.Name): not installed on this $device device. Nothing to do."
    $script:ImExitCode = 0; return
  }

  # 3. The latest release, in the best architecture the source has.
  $rel = Find-ImTargetRelease $L $pref $inst
  if (-not $rel) { Write-Output "$($L.Name): the source offers no build for $($pref -join '/')."; return }
  $latest = ConvertTo-ImVersion $rel.Version
  if (-not $latest) { Write-Output "Can't read the source's version '$($rel.Version)'."; return }
  Write-Output ("{0}: device {1}. Installed: {2}. Latest: {3} ({4}, from {5})." -f $L.Name, $device, $haveText, $rel.Version, $rel.Arch, $L.Source.Type)

  $plan = Get-ImPlan -Installed $inst -TargetArch $rel.Arch -Latest $latest -LatestText $rel.Version `
                     -Preference $pref -Pending $pending -InstallIfMissing $InstallIfMissing
  $open = @()
  foreach ($p in @($L.Processes)) { if ($p) { $open += @(Get-Process -Name $p -ErrorAction SilentlyContinue) } }
  Write-Output ("Plan: {0}. Processes open: {1}." -f $plan.Text, $open.Count)

  if ($plan.Action -in 'NotInstalled', 'UpToDate', 'KeepBetter') {
    if ($pending -and $plan.Action -eq 'UpToDate' -and -not $ReportOnly) { Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue }
    $script:ImExitCode = 0; return
  }
  # Some vendors don't allow some changes (see the label's Block).
  $why = if ($L.Block) { & $L.Block $plan.Action $inst $rel.Arch }
  if ($why) { Write-Output "Not supported: $why" }
  if ($ReportOnly) { Write-Output 'Report only: nothing changed.'; $script:ImExitCode = 0; return }
  if ($why) { Write-Output 'Nothing changed.'; return }

  # 4. Don't replace files under a running app.
  if ($open.Count) {
    if (-not $CloseRunning) { Write-Output "$($L.Name) is open. Skipping; the next run will try again."; $script:ImExitCode = 2; return }
    Write-Output "Closing $($L.Name)."
    $open | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 5
  }

  $work = Join-Path ([IO.Path]::GetTempPath()) ('Installomatic-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory -Path $work -Force | Out-Null
  try {
    # 5. Download and check. 6. Uninstall a wrong-architecture build. 7. Install.
    Save-ImInstaller $L $rel $work
    # An unversioned download URL may serve a different build than the feed said: trust the file.
    $served = if ($L.Installer.TrustServedVersion) { ConvertTo-ImVersion $script:ImMsiVersion }
    if ($served -and $served -ne $latest) {
      Write-Output "The vendor served $script:ImMsiVersion (the version feed said $($rel.Version)); judging against what was served."
      $latest = $served
      if ($plan.Action -eq 'Update' -and $inst.Version -ge $latest) { Write-Output 'Already at the version the vendor serves. Nothing to do.'; $script:ImExitCode = 0; return }
    }
    if ($plan.Action -eq 'Swap') { Invoke-ImUninstall $L $inst $marker }
    Write-Output "Installing $($L.Name) $($rel.Version) ($($rel.Arch))."
    Invoke-ImInstall $L $script:ImDownloaded

    # 8. Pass or fail on what's on disk.
    $want = $rel.Arch; $ok = $false; $deadline = (Get-Date).AddMinutes($script:ImVerifyMinutes)
    do {
      Start-Sleep -Seconds 3
      $after = Get-ImInstalledApp $L
      $ok = $after.Exe -and $after.Arch -eq $want -and $after.Version -ge $latest
    } until ($ok -or (Get-Date) -gt $deadline)
    if ($ok) {
      Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
      Write-Output "Installed: $($after.Entry.DisplayName) $($after.Version) ($($after.Arch)) at $($after.Exe)."
      $script:ImExitCode = 0; return
    }
    Write-Output ("{0} {1} ({2}) not found after install. On disk now: {3} {4} ({5})." -f $L.Name, $rel.Version, $want, $after.Exe, $after.Version, $after.Arch)
    if (Test-Path -LiteralPath $marker) { Write-ImMissingApp $L }
    $script:ImExitCode = 1   # not the installer's own code (shown above): a 2 would read as 'skipped'
  } catch {
    Write-Output "Error: $($_.Exception.Message)"
    $script:ImExitCode = 1
    if ((Test-Path -LiteralPath $marker) -and -not (Get-ImInstalledApp $L).Exe) { Write-ImMissingApp $L }
  } finally {
    if (-not $script:ImKeepWork) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
  }
}
