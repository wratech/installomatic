<#
.SYNOPSIS
  Tests for dist/Installomatic.ps1. Changes nothing on the device: every run is report-only,
  and installers are only downloaded to a temp folder to check them, never run.
  powershell.exe -NoProfile -File .\tests\Test-Installomatic.ps1 [-SkipNetwork] [-SkipDownloads]
#>
param([switch]$SkipNetwork, [switch]$SkipDownloads)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$InstallomaticNoRun = $true
. (Join-Path $PSScriptRoot '..\dist\Installomatic.ps1')

$script:fail = 0; $script:pass = 0
function Check([string]$What, [bool]$Ok, [string]$Detail = '') {
  if ($Ok) { $script:pass++; Write-Output "PASS  $What" } else { $script:fail++; Write-Output "FAIL  $What  $Detail" }
}

# --- Version normaliser ----------------------------------------------------------------------
Check 'version 26.06 = 26.6.0.0'      ((ConvertTo-ImVersion '26.06') -eq [version]'26.6.0.0')
Check 'version 153.9.0esr'            ((ConvertTo-ImVersion '153.9.0esr') -eq [version]'153.9.0.0')
Check 'version 163.0b7'               ((ConvertTo-ImVersion '163.0b7') -eq [version]'163.0.0.0')
Check 'version single part 7'         ((ConvertTo-ImVersion '7') -eq [version]'7.0.0.0')
Check 'version junk -> null'          ($null -eq (ConvertTo-ImVersion 'latest'))
Check 'version 162.0.2 < 162.0.10'    ((ConvertTo-ImVersion '162.0.2') -lt (ConvertTo-ImVersion '162.0.10'))

# --- Plan (pure) -----------------------------------------------------------------------------
$arm = @('arm64', 'x64', 'x86'); $x64 = @('x64', 'x86')
function P($present, $arch, $ver, $target, $latest, $pref, $pending = $false, $iim = $false) {
  $i = [pscustomobject]@{ Present = $present; Arch = $arch; Version = $(if ($ver) { ConvertTo-ImVersion $ver }) }
  (Get-ImPlan -Installed $i -TargetArch $target -Latest (ConvertTo-ImVersion $latest) -LatestText $latest -Preference $pref -Pending $pending -InstallIfMissing $iim).Action
}
Check 'plan: arm64 current -> UpToDate'                   ((P $true 'arm64' '162.0.2' 'arm64' '162.0.2' $arm) -eq 'UpToDate')
Check 'plan: arm64 older -> Update'                       ((P $true 'arm64' '161.0'   'arm64' '162.0.2' $arm) -eq 'Update')
Check 'plan: x64 on arm64 device -> Swap'                 ((P $true 'x64'   '162.0.2' 'arm64' '162.0.2' $arm) -eq 'Swap')
Check 'plan: x86 on arm64 device -> Swap'                 ((P $true 'x86'   '162.0.2' 'arm64' '162.0.2' $arm) -eq 'Swap')
Check 'plan: arm64 on x64 device -> Swap'                 ((P $true 'arm64' '162.0.2' 'x64'   '162.0.2' $x64) -eq 'Swap')
Check 'plan: x86 on x64 device -> Swap'                   ((P $true 'x86'   '162.0.2' 'x64'   '162.0.2' $x64) -eq 'Swap')
Check 'plan: x64-only app on arm64, x64 installed -> UpToDate (no swap loop)' ((P $true 'x64' '24.1' 'x64' '24.1' $arm) -eq 'UpToDate')
Check 'plan: arm64 installed, source x64 only -> KeepBetter' ((P $true 'arm64' '24.0' 'x64' '24.1' $arm) -eq 'KeepBetter')
Check 'plan: missing -> NotInstalled'                     ((P $false $null $null 'arm64' '162.0.2' $arm) -eq 'NotInstalled')
Check 'plan: missing + InstallIfMissing -> Install'       ((P $false $null $null 'arm64' '162.0.2' $arm $false $true) -eq 'Install')
Check 'plan: missing + swap marker -> Reinstall'          ((P $false $null $null 'arm64' '162.0.2' $arm $true) -eq 'Reinstall')
Check 'plan: entry but no exe -> Repair'                  ((P $true $null $null 'arm64' '162.0.2' $arm) -eq 'Repair')

Check 'adobeacrobat on arm64 -> x86 only' (((Get-ImArchPreference 'arm64' @('x64','x86') @{ arm64 = @('x86') }) -join ',') -eq 'x86')
Check 'adobeacrobat on x64 -> x64 then x86' (((Get-ImArchPreference 'x64' @('x64','x86') @{ arm64 = @('x86') }) -join ',') -eq 'x64,x86')

# --- Simulated end-to-end runs (real labels, faked device/installed/release) -----------------
$realDevice = ${function:Get-ImDeviceArch}; $realInstalled = ${function:Get-ImInstalledApp}; $realRelease = ${function:Get-ImRelease}
function Sim([string]$Label, [string]$Device, $Installed, [string]$LatestVer, [hashtable]$Opt = @{}) {
  $script:simDevice = $Device; $script:simInstalled = $Installed; $script:simVer = $LatestVer
  if ($Device)    { Set-Item function:Get-ImDeviceArch { $script:simDevice } } else { Set-Item function:Get-ImDeviceArch $realDevice }
  if ($Installed) { Set-Item function:Get-ImInstalledApp { param($L) $script:simInstalled } } else { Set-Item function:Get-ImInstalledApp $realInstalled }
  if ($LatestVer) {
    Set-Item function:Get-ImRelease { param($L, $A, $I) $r = & $realRelease $L $A $I; if ($r) { $r.Version = $script:simVer }; $r }
  } else { Set-Item function:Get-ImRelease $realRelease }
  $out = Invoke-Installomatic -LabelName $Label -ReportOnly ([bool]$Opt.ReportOnly -or -not $Opt.ContainsKey('ReportOnly')) -InstallIfMissing ([bool]$Opt.InstallIfMissing) -CloseRunning $false
  Set-Item function:Get-ImDeviceArch $realDevice; Set-Item function:Get-ImInstalledApp $realInstalled; Set-Item function:Get-ImRelease $realRelease
  @{ Out = ($out -join "`n"); Code = $script:ImExitCode }
}
function Inst($arch, $ver, $name = 'Mozilla Firefox (x64 en-US)') {
  [pscustomobject]@{ Present = $true; Entry = [pscustomobject]@{ DisplayName = $name }; InstallDir = 'C:\Fake'; Exe = 'C:\Fake\app.exe'; Arch = $arch; Version = (ConvertTo-ImVersion $ver) }
}
$none = [pscustomobject]@{ Present = $false; Entry = $null; InstallDir = $null; Exe = $null; Arch = $null; Version = $null }

if (-not $SkipNetwork) {
  $allLabels = @($script:ImLabels.Keys | Where-Object { $_ -ne 'fake-open' } | Sort-Object)
  foreach ($l in $allLabels) {
    $lab = $script:ImLabels[$l]
    $tgt = (Get-ImArchPreference 'arm64' $lab.Architectures $lab.DeviceArchitectures)[0]   # best build on an ARM64 device
    $tgt64 = (Get-ImArchPreference 'x64' $lab.Architectures $lab.DeviceArchitectures)[0]   # best build on an x64 device
    $r = Sim $l $null $null $null
    Write-Output "      real   [$l] $($r.Out -replace "`n", ' | ')"
    Check "real state, $l -> exit 0" ($r.Code -eq 0)

    $r = Sim $l 'x64' $null $null
    Write-Output "      x64dev [$l] $($r.Out -replace "`n", ' | ')"
    Check "simulated x64 device, $l -> $tgt64 build" ($r.Code -eq 0 -and ($r.Out -match "Latest: \S+ \($tgt64," -or $r.Out -match 'not installed'))

    $r = Sim $l $null $null '999.0'
    Write-Output "      newer  [$l] $($r.Out -replace "`n", ' | ')"
    Check "simulated newer release, $l -> update or install" ($r.Code -eq 0 -and ($r.Out -match "Plan: (update .* to|replace the \S+ build with) $tgt 999.0" -or $r.Out -match 'not installed'))

    $r = Sim $l $null $none $null
    Check "simulated not installed, $l -> nothing to do" ($r.Out -match 'not installed' -and $r.Code -eq 0)
    $r = Sim $l $null $none $null @{ InstallIfMissing = $true }
    Write-Output "      none+I [$l] $($r.Out -replace "`n", ' | ')"
    Check "simulated not installed + InstallIfMissing, $l -> install $tgt" ($r.Out -match "Plan: install $tgt" -and $r.Code -eq 0)

    $wrong = if ($tgt -eq 'x64' -or $tgt -eq 'arm64') { $(if ($tgt -eq 'arm64') { 'x64' } else { 'x86' }) } else { 'x64' }
    $r = Sim $l $null (Inst $wrong '1.0') $null
    Write-Output "      wrong  [$l] $($r.Out -replace "`n", ' | ')"
    Check "simulated wrong arch ($wrong on arm64), $l -> swap to $tgt" ($r.Out -match "Plan: replace the $wrong build with $tgt" -and $r.Code -eq 0)
  }
  # Firefox keeps the installed locale.
  $rel = Get-ImRelease $script:ImLabels['firefox'] 'arm64' (Inst 'x64' '1.0' 'Mozilla Firefox (x64 de)')
  Check 'firefox keeps installed locale (de)' ($rel.Url -match '/win64-aarch64/de/')

  # Each vendor/GitHub label must give exactly one download per architecture.
  foreach ($l in $allLabels) {
    foreach ($a in $script:ImLabels[$l].Architectures) {
      try {
        $rel = Get-ImRelease $script:ImLabels[$l] $a $null
        $code = try { $q = [Net.WebRequest]::Create($rel.Url); $q.Method = 'HEAD'; $q.AllowAutoRedirect = $true; $q.UserAgent = $script:ImUserAgent; $resp = $q.GetResponse(); [int]$resp.StatusCode; $resp.Close() } catch { $_.Exception.Message }
        Check "source $l $a -> download exists (HTTP $code)" ($code -eq 200) $rel.Url; Write-Output "      $l $a $($rel.Version) $($rel.Url)"
      }
      catch { Check "source $l $a -> one download" $false $_.Exception.Message }
    }
  }
  # --- Download checks: download only, never run -------------------------------------------
  if (-not $SkipDownloads) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('Installomatic-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
      foreach ($l in 'firefox', 'googlechrome', '7zip', 'zoom', 'ringcentral') {
        $lab = $script:ImLabels[$l]
        $rel = Get-ImRelease $lab 'arm64' $null
        $d = Join-Path $tmp $l; New-Item -ItemType Directory $d | Out-Null
        try { $o = Save-ImInstaller $lab $rel $d; Check "download + verify $l arm64" $true; $o | ForEach-Object { Write-Output "      $_" } }
        catch { Check "download + verify $l arm64" $false $_.Exception.Message }
        if ($l -eq '7zip') {
          $bad = $rel.PSObject.Copy(); $bad.Sha256 = ('0' * 64)
          try { $null = Test-ImInstaller $lab $bad $script:ImDownloaded; Check '7zip wrong hash is refused' $false }
          catch { Check '7zip wrong hash is refused' ($_.Exception.Message -match 'mismatch') }
        }
        if ($l -eq 'firefox') {
          $L2 = $lab.Clone(); $L2.Publisher = 'O=Someone Else'
          try { $null = Test-ImInstaller $L2 $rel $script:ImDownloaded; Check 'wrong publisher is refused' $false }
          catch { Check 'wrong publisher is refused' ($_.Exception.Message -match 'not trusted') }
        }
        if ($l -eq 'googlechrome') { Write-Output "      MSI ProductVersion read from file: $script:ImMsiVersion (feed said $($rel.Version))"; Check 'chrome MSI version readable' ([bool](ConvertTo-ImVersion $script:ImMsiVersion)) }
        Write-Output ("      PE of downloaded {0}: {1}" -f $l, (Get-ImPEMachine $script:ImDownloaded))
      }
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

# --- Open app -> exit 2 before any download (fake label watching this PowerShell process) ----
$fake = $script:ImLabels['7zip'].Clone(); $fake.Processes = @('powershell'); $fake.Name = 'Fake'
$script:ImLabels['fake-open'] = $fake
if (-not $SkipNetwork) {
  Set-Item function:Get-ImInstalledApp { param($L) [pscustomobject]@{ Present = $true; Entry = [pscustomobject]@{ DisplayName = '7-Zip' }; InstallDir = 'C:\Fake'; Exe = 'C:\Fake\7z.exe'; Arch = 'arm64'; Version = [version]'1.0.0.0' } }
  Set-Item function:Save-ImInstaller { throw 'must not download' }
  $out = Invoke-Installomatic -LabelName 'fake-open' -ReportOnly $false -InstallIfMissing $false -CloseRunning $false
  Write-Output "      open   $($out -join ' | ')"
  Check 'app open -> exit 2, no download' ($script:ImExitCode -eq 2 -and ($out -join ' ') -match 'is open. Skipping')
  Set-Item function:Get-ImInstalledApp $realInstalled
}

# --- Uninstall command each label would use against what's really installed ----------------
foreach ($l in @($script:ImLabels.Keys | Where-Object { $_ -ne 'fake-open' } | Sort-Object)) {
  $lab = $script:ImLabels[$l]; $i = Get-ImInstalledApp $lab
  if (-not $i.Present) { Write-Output "      uninstall [$l] not installed"; continue }
  $c = Get-ImUninstallCommand $lab $i
  Write-Output ("      uninstall [{0}] entry '{1}' (MSI={2}) -> `"{3}`" {4}" -f $l, $i.Entry.DisplayName, $i.Entry.WindowsInstaller, $c.Exe, $c.Args)
  Check "uninstaller exists for $l" (Test-Path -LiteralPath $c.Exe)
}

Write-Output ''
Write-Output "$script:pass passed, $script:fail failed."
if ($script:fail) { exit 1 } else { exit 0 }
