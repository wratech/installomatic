<#
.SYNOPSIS
  Installomatic: install or update a Windows app, by label, in the build that matches this
  device's CPU (ARM64, x64 or x86), straight from the vendor.

.DESCRIPTION
  Built file. Do not edit dist/Installomatic.ps1 by hand: edit src/ and labels/, then run build.ps1.

  Exit codes: 0 = done, up to date, or nothing to do; 1 = error; 2 = skipped because the app is open.

.EXAMPLE
  .\Installomatic.ps1 -Label firefox -ReportOnly
.EXAMPLE
  .\Installomatic.ps1 -Label 7zip -InstallIfMissing -CloseRunning
.EXAMPLE
  .\Installomatic.ps1 -ListLabels
#>
[CmdletBinding()]
param(
  [string]$Label,
  [switch]$ReportOnly,
  [switch]$InstallIfMissing,
  [switch]$CloseRunning,
  [switch]$ListLabels
)

# ----------------------------------------------------------------------------------------------
# Settings for tools that can't pass arguments (e.g. a PDQ Connect PowerShell step).
# Edit these in your copy. Parameters given on the command line win over these.
$DefaultLabel            = ''        # e.g. 'firefox'
$DefaultReportOnly       = $false    # $true: say what would happen, change nothing
$DefaultInstallIfMissing = $false    # $true: also install where the app isn't installed
$DefaultCloseRunning     = $false    # $true: close the app if open, instead of skipping (exit 2)
$UserAgent               = ''        # sent to the GitHub API; default 'Installomatic/<version>'.
# ----------------------------------------------------------------------------------------------

#region engine/00-Init.ps1
# Run-wide state.
$script:ImVersion      = '0.1.0'
$script:ImUserAgent    = if ($UserAgent) { $UserAgent } else { "Installomatic/$script:ImVersion" }
$script:ImLabels       = [ordered]@{}
$script:ImExitCode     = 1
$script:ImLastExitCode = $null
$script:ImDownloaded   = $null
$script:ImMsiVersion   = $null
$script:ImKeepWork     = $false   # set when an installer is still running, so its files aren't deleted
$script:ImProcessMinutes = 45     # longest wait for one installer or uninstaller
$script:ImVerifyMinutes  = 5      # after the installer exits, how long the app may take to appear
#endregion

#region engine/10-Util.ps1
# Small helpers with no side effects.

$script:ImArchMachine = @{ 'arm64' = 0xAA64; 'x64' = 0x8664; 'x86' = 0x014C }
$script:ImMachineArch = @{ 0xAA64 = 'arm64'; 0x8664 = 'x64'; 0x014C = 'x86' }

function ConvertTo-ImVersion {
  # One normaliser for source and file versions. Takes the leading dotted number and pads it to
  # four parts, so '26.06' equals '26.6.0.0', '153.9.0esr' is 153.9.0.0 and '163.0b7' is 163.0.0.0.
  param([string]$Text)
  if (-not $Text) { return $null }
  if ($Text -notmatch '^\s*[vV]?(\d+(?:\.\d+){0,3})') { return $null }
  try {
    $p = @($Matches[1].Split('.') | ForEach-Object { [int]$_ })
    while ($p.Count -lt 4) { $p += 0 }
    return New-Object Version $p[0], $p[1], $p[2], $p[3]
  } catch { return $null }
}

function Get-ImPEMachine {
  # CPU type from an exe's PE header: 0xAA64 ARM64, 0x8664 x64, 0x014C x86. Returns 'arm64', 'x64', 'x86' or $null.
  # Known limit: ARM64EC binaries report x64 here.
  param([string]$Path)
  try {
    $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
      $br = New-Object IO.BinaryReader($fs)
      $fs.Position = 0x3C; $fs.Position = $br.ReadInt32() + 4
      return $script:ImMachineArch[[int]$br.ReadUInt16()]
    } finally { $fs.Dispose() }
  } catch { return $null }
}

function Get-ImFileVersion {
  # Field: ProductVersion or FileVersion (text), or FileParts (the four numbers of the binary file
  # version, for apps whose version text isn't plain dotted numbers).
  param([string]$Path, [string]$Field = 'ProductVersion')
  try {
    $vi = (Get-Item -LiteralPath $Path).VersionInfo
    $v = if ($Field -ne 'FileParts') { ConvertTo-ImVersion $vi.$Field }
    if (-not $v) { $v = New-Object Version $vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart }
    return $v
  } catch { return $null }
}

function Expand-ImPath {
  # Tokens: {InstallDir} {ProgramFiles} {ProgramFilesX86}. Uses ProgramW6432 so an emulated x86 host
  # still sees the real Program Files.
  param([string]$Path, [string]$InstallDir)
  $pf = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
  $pf86 = ${env:ProgramFiles(x86)}; if (-not $pf86) { $pf86 = $pf }
  if ($Path -match '\{InstallDir\}' -and -not $InstallDir) { return $null }
  $Path.Replace('{InstallDir}', [string]$InstallDir).Replace('{ProgramFilesX86}', $pf86).Replace('{ProgramFiles}', $pf)
}

function Split-ImCommandLine {
  # '"C:\x y\a.exe" /S' -> exe 'C:\x y\a.exe', args '/S'. Also handles unquoted paths ending in .exe.
  param([string]$CommandLine)
  $c = $CommandLine.Trim()
  if ($c -match '^"([^"]+)"\s*(.*)$') { return @{ Exe = $Matches[1]; Args = $Matches[2] } }
  if ($c -match '^(.+?\.exe)\s*(.*)$') { return @{ Exe = $Matches[1]; Args = $Matches[2] } }
  return @{ Exe = $c; Args = '' }
}
#endregion

#region engine/20-Device.ps1
# What this device is.

function Get-ImDeviceArch {
  # WMI, because the host PowerShell may run emulated (x64 or x86 on ARM64), where
  # PROCESSOR_ARCHITECTURE lies. Win32_Processor.Architecture: 12 ARM64, 9 x64, 0 x86.
  if (-not [Environment]::Is64BitOperatingSystem) { return 'x86' }
  $cpu = [int](Get-CimInstance Win32_Processor | Select-Object -First 1).Architecture
  switch ($cpu) {
    12 { return 'arm64' }
    9  { return 'x64' }
    0  { return 'x86' }
    default { throw "Unsupported CPU architecture (Win32_Processor.Architecture=$cpu)." }
  }
}

function Get-ImArchPreference {
  # Best build first. An ARM64 device runs x64 and x86 under emulation, an x64 device runs x86.
  # PerDevice (a label's DeviceArchitectures) replaces the order for one kind of device, for vendors
  # that support only a specific build there (e.g. Adobe: only 32-bit Acrobat on ARM64).
  param([string]$DeviceArch, [string[]]$Allowed, [hashtable]$PerDevice)
  $order = switch ($DeviceArch) { 'arm64' { 'arm64', 'x64', 'x86' } 'x64' { 'x64', 'x86' } default { , 'x86' } }
  if ($PerDevice -and $PerDevice[$DeviceArch]) { $order = @($PerDevice[$DeviceArch]) }
  if ($Allowed) { $order = @($order | Where-Object { $Allowed -contains $_ }) }
  , @($order)
}
#endregion

#region engine/30-Installed.ps1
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
#endregion

#region engine/40-Sources.ps1
# Where the latest release comes from. Each source returns, for one architecture, either $null
# (no build for it) or: Arch, Version (string), Url, Sha256 (optional).

$script:ImSourceCache = @{}

function Get-ImGitHubRelease {
  # A vendor's own GitHub releases (latest, not pre-release). Version from the tag; one asset per
  # architecture picked by regex; SHA256 from GitHub's asset digest.
  # Note: the GitHub API allows 60 unauthenticated calls an hour per IP.
  param([hashtable]$Source, [string]$Arch)
  $pattern = $Source.Assets[$Arch]; if (-not $pattern) { return $null }
  $key = "github|$($Source.Repo)"
  if (-not $script:ImSourceCache.ContainsKey($key)) {
    $script:ImSourceCache[$key] = Invoke-RestMethod -Uri "https://api.github.com/repos/$($Source.Repo)/releases/latest" -UserAgent $script:ImUserAgent -UseBasicParsing
  }
  $rel = $script:ImSourceCache[$key]
  $assets = @($rel.assets | ForEach-Object { $_ } | Where-Object { $_.name -match $pattern })
  if ($assets.Count -eq 0) { return $null }
  if ($assets.Count -gt 1) { throw ("GitHub asset pattern '{0}' matched {1} files in {2}: {3}" -f $pattern, $assets.Count, $Source.Repo, (($assets | ForEach-Object { $_.name }) -join ' ')) }
  $sha = if ([string]$assets[0].digest -match '^sha256:([0-9a-fA-F]{64})$') { $Matches[1] } else { '' }
  $ver = [string]$rel.tag_name -replace '^[vV]', ''
  [pscustomobject]@{ Arch = $Arch; Version = $ver; Url = [string]$assets[0].browser_download_url; Sha256 = $sha }
}

function Get-ImRelease {
  param([hashtable]$Label, [string]$Arch, $Installed)
  $s = $Label.Source
  switch ($s.Type) {
    'github'    { return Get-ImGitHubRelease $s $Arch }
    'vendor'    {
      $r = & $s.Latest $Arch $Installed
      if (-not $r) { return $null }
      return [pscustomobject]@{ Arch = $Arch; Version = [string]$r.Version; Url = [string]$r.Url; Sha256 = [string]$r.Sha256 }
    }
    default     { throw "Unknown source type '$($s.Type)'." }
  }
}

function Find-ImTargetRelease {
  # The best build the source offers for this device, in preference order.
  param([hashtable]$Label, [string[]]$Preference, $Installed)
  foreach ($a in $Preference) {
    $r = Get-ImRelease $Label $a $Installed
    if ($r -and $r.Url) { return $r }
  }
  return $null
}
#endregion

#region engine/50-Plan.ps1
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
#endregion

#region engine/60-Actions.ps1
# Things that change the device. All of them throw on failure; output goes through Write-Output
# only (a tool like PDQ Connect may fail a step on anything written to the error stream).

function Save-ImInstaller {
  # Downloads to Folder and checks it before anything runs it. Publisher check needs a Valid
  # Authenticode signature whose subject matches the label's Publisher regex. The sha256 check
  # compares against the hash the vendor's release lists (weaker: it comes from the same place as the file).
  param([hashtable]$Label, $Release, [string]$Folder)
  $name = [Uri]::UnescapeDataString(([Uri]$Release.Url).Segments[-1])
  if (-not $name -or $name -eq '/') { $name = 'installer.' + $Label.Installer.Type }
  $file = Join-Path $Folder $name
  Write-Output "Downloading $($Release.Url)"
  Invoke-WebRequest -Uri $Release.Url -OutFile $file -UseBasicParsing
  Test-ImInstaller $Label $Release $file
  $script:ImDownloaded = $file
  $script:ImMsiVersion = if ($Label.Installer.Type -eq 'msi') { Get-ImMsiVersion $file }
}

function Get-ImMsiVersion {
  # ProductVersion straight from an .msi, without installing it. For vendors whose download URL
  # carries no version, this says what was actually served.
  param([string]$Path)
  try {
    $wi = New-Object -ComObject WindowsInstaller.Installer
    $db = $wi.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $wi, @($Path, 0))
    $view = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @("SELECT Value FROM Property WHERE Property='ProductVersion'"))
    [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
    $rec = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
    $v = if ($rec) { $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, 1) }
    [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($view)
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($db)
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wi)
    return [string]$v
  } catch { return $null }
}

function Test-ImInstaller {
  param([hashtable]$Label, $Release, [string]$File)
  $checked = $false
  if ($Label.Verify -eq 'sha256' -or $Label.Sha256Check) {
    if (-not $Release.Sha256) { throw 'The label wants a sha256 check, but the source gave no hash.' }
    $h = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash
    if ($h -ne $Release.Sha256.ToUpper()) { throw "Installer hash mismatch: got $h, source says $($Release.Sha256)." }
    Write-Output "SHA256 matches the source ($h). Note: checked against the vendor's published hash, not a signature."
    $checked = $true
  }
  if ($Label.Publisher) {
    $sig = Get-AuthenticodeSignature -FilePath $File
    $subject = if ($sig.SignerCertificate) { $sig.SignerCertificate.Subject } else { '' }
    if ($sig.Status -ne 'Valid' -or $subject -notmatch $Label.Publisher) {
      throw "Installer signature not trusted: $($sig.Status) / '$subject' (expected a Valid signature matching '$($Label.Publisher)')."
    }
    Write-Output "Signature Valid: $subject"
    $checked = $true
  }
  if (-not $checked) { throw 'The label has neither Publisher nor Verify = sha256; refusing to run an unchecked installer.' }
}

function Invoke-ImProcess {
  param([string]$FilePath, [string]$Arguments)
  Write-Output "Running: `"$FilePath`" $Arguments"
  # Waits for this process only. Start-Process -Wait also waits for everything the process leaves
  # behind, so an installer that starts the app's background processes would never return.
  $start = @{ FilePath = $FilePath; PassThru = $true; WindowStyle = 'Hidden' }
  if ($Arguments) { $start.ArgumentList = $Arguments }
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $p = Start-Process @start
  $null = $p.Handle      # without this, PowerShell 5.1 can lose the exit code
  if (-not $p.WaitForExit([int]($script:ImProcessMinutes * 60000))) {
    $script:ImKeepWork = $true
    throw "'$(Split-Path $FilePath -Leaf)' was still running after $script:ImProcessMinutes minutes. It was left running."
  }
  $script:ImLastExitCode = $p.ExitCode
  Write-Output ("Exit code: {0} (after {1:n0}s)" -f $p.ExitCode, $clock.Elapsed.TotalSeconds)
}

function Get-ImUninstallCommand {
  # Order: the entry's own MSI product code; the label's Uninstall; the entry's QuietUninstallString.
  param([hashtable]$Label, $Installed)
  $e = $Installed.Entry
  if ($e.WindowsInstaller -eq 1 -and $e.KeyName -match '^\{[0-9A-Fa-f-]+\}$') {
    return @{ Exe = "$env:windir\System32\msiexec.exe"; Args = "/x $($e.KeyName) /qn /norestart" }
  }
  $u = $Label.Uninstall
  if ($u) {
    if ($u.Command) { $exe = Expand-ImPath $u.Command $Installed.InstallDir; return @{ Exe = $exe; Args = [string]$u.Args } }
    if ($u.UseUninstallString -and $e.UninstallString) {
      $c = Split-ImCommandLine $e.UninstallString
      return @{ Exe = $c.Exe; Args = (($c.Args + ' ' + [string]$u.Args).Trim()) }
    }
  }
  if ($e.QuietUninstallString) { return Split-ImCommandLine $e.QuietUninstallString }
  throw "No silent uninstall known for '$($e.DisplayName)'. Add an Uninstall entry to the label."
}

function Invoke-ImUninstall {
  param([hashtable]$Label, $Installed, [string]$Marker)
  $cmd = Get-ImUninstallCommand $Label $Installed
  if (-not (Test-Path -LiteralPath $cmd.Exe)) { throw "Uninstaller not found: $($cmd.Exe)" }
  New-Item -ItemType Directory -Path (Split-Path $Marker) -Force | Out-Null
  Set-Content -LiteralPath $Marker -Encoding Ascii -Value ('{0:u} uninstalling {1} {2} ({3})' -f (Get-Date), $Installed.Entry.DisplayName, $Installed.Version, $Installed.Arch)
  Write-Output "Uninstalling $($Installed.Entry.DisplayName) $($Installed.Version) ($($Installed.Arch))."
  Invoke-ImProcess $cmd.Exe $cmd.Args
  # Some uninstallers hand off to a copy of themselves in TEMP, so wait for the exe to go.
  $deadline = (Get-Date).AddMinutes(5)
  while ((Test-Path -LiteralPath $Installed.Exe) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 3 }
  if (Test-Path -LiteralPath $Installed.Exe) { throw "Uninstall didn't finish within 5 minutes ($($Installed.Exe) is still there)." }
  Start-Sleep -Seconds 5
}

function Invoke-ImInstall {
  param([hashtable]$Label, [string]$File)
  $i = $Label.Installer
  $extra = [string]$i.Args
  switch ($i.Type) {
    'msi'  { Invoke-ImProcess "$env:windir\System32\msiexec.exe" ("/i `"$File`" /qn /norestart $extra").Trim() }
    'nsis' { Invoke-ImProcess $File ("/S $extra").Trim() }
    'inno' { Invoke-ImProcess $File ("/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- $extra").Trim() }
    'exe'  { if (-not $extra) { throw "Installer type 'exe' needs Installer.Args." }; Invoke-ImProcess $File $extra }
    default { throw "Unknown installer type '$($i.Type)'." }
  }
}
#endregion

#region engine/90-Main.ps1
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
#endregion

#region labels
$script:ImLabels['7zip'] = # 7-Zip, from 7-Zip's own GitHub releases (ip7z/7zip). The .exe installers are the only ones with an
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
$script:ImLabels['adobeacrobat'] = # Adobe Acrobat (the unified Reader/Acrobat app), machine-wide, straight from Adobe, English (US).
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
$script:ImLabels['citrixworkspace'] = # Citrix Workspace app, machine-wide, straight from Citrix.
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
$script:ImLabels['firefox'] = # Mozilla Firefox, release channel, machine-wide. ESR and per-user installs are left alone.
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
$script:ImLabels['googlechrome'] = # Google Chrome, Stable channel, enterprise MSI (machine-wide), straight from Google.
# Version: Google's VersionHistory API, the newest Stable release rolled out to at least half of
# users. The MSI URL carries no version, so the engine also reads the downloaded MSI's own
# ProductVersion and judges the result against what Google actually served.
@{
  Name          = 'Google Chrome'
  Processes     = @('chrome')
  Architectures = @('arm64', 'x64', 'x86')
  Detect        = @{
    DisplayName  = '^Google Chrome$'
    Exe          = @('{InstallDir}\chrome.exe',
                     '{ProgramFiles}\Google\Chrome\Application\chrome.exe',
                     '{ProgramFilesX86}\Google\Chrome\Application\chrome.exe')
    VersionField = 'ProductVersion'
  }
  Installer     = @{ Type = 'msi'; TrustServedVersion = $true }
  # Used only when Chrome's entry isn't the MSI one (setup.exe --uninstall --system-level).
  Uninstall     = @{ UseUninstallString = $true; Args = '--force-uninstall' }
  Publisher     = 'O=Google LLC'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $platform = @{ arm64 = 'win_arm64'; x64 = 'win64'; x86 = 'win' }[$Arch]
      $file     = @{ arm64 = 'googlechromestandaloneenterprise_arm64.msi'; x64 = 'googlechromestandaloneenterprise64.msi'; x86 = 'googlechromestandaloneenterprise.msi' }[$Arch]
      $r = Invoke-RestMethod -Uri "https://versionhistory.googleapis.com/v1/chrome/platforms/$platform/channels/stable/versions/all/releases?filter=endtime=none" -UseBasicParsing
      $v = @($r.releases | ForEach-Object { $_ } | Where-Object { [double]$_.fraction -ge 0.5 } |
             Sort-Object { ConvertTo-ImVersion $_.version } -Descending)[0].version
      if (-not $v) { return $null }
      @{ Version = $v; Url = "https://dl.google.com/dl/chrome/install/$file" }
    }
  }
}
$script:ImLabels['ringcentral'] = # RingCentral desktop app, machine-wide MSI, straight from RingCentral. x64 and ARM64 only.
# Version: the app's own update feed (latest.yml). The versioned MSIs sit beside it.
# Note: the ARM64 MSI registers under WOW6432Node and installs into Program Files (x86), but the
# exe is native ARM64; Installomatic judges by the exe, so that's fine.
@{
  Name          = 'RingCentral'
  Processes     = @('RingCentral')
  Architectures = @('arm64', 'x64')
  Detect        = @{
    DisplayName  = '^RingCentral$'
    Exe          = @('{InstallDir}\RingCentral.exe', '{ProgramFiles}\RingCentral\RingCentral.exe', '{ProgramFilesX86}\RingCentral\RingCentral.exe')
    VersionField = 'ProductVersion'
  }
  Installer     = @{ Type = 'msi' }
  Publisher     = 'O="?RingCentral, Inc\.'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $yml = Invoke-RestMethod -Uri 'https://app.ringcentral.com/download/latest.yml' -UseBasicParsing
      if ([string]$yml -notmatch '(?m)^version:\s*([0-9.]+)\s*$') { return $null }
      $v = $Matches[1]
      @{ Version = $v; Url = "https://app.ringcentral.com/download/RingCentral-$v-$Arch.msi" }
    }
  }
}
$script:ImLabels['zoom'] = # Zoom Workplace (desktop client), machine-wide MSI, straight from Zoom.
# Version: Zoom's own download API, which lists the x64, ARM64 and 32-bit builds separately
# (the 32-bit build can be a release line behind). Download URLs carry the version.
@{
  Name          = 'Zoom Workplace'
  Processes     = @('Zoom')
  Architectures = @('arm64', 'x64', 'x86')
  Detect        = @{
    DisplayName  = '^Zoom( Workplace)?( \((64-bit|32-bit|ARM64)\))?$'
    Exclude      = 'VDI|Plugin|Rooms|Outlook|Notes'
    Exe          = @('{InstallDir}\bin\Zoom.exe', '{ProgramFiles}\Zoom\bin\Zoom.exe', '{ProgramFilesX86}\Zoom\bin\Zoom.exe')
    VersionField = 'FileParts'          # Zoom's version text is like "7.2.5 (51704)"
  }
  Installer     = @{ Type = 'msi'; Args = 'ZoomAutoUpdate=1' }
  Publisher     = 'O="?Zoom (Video )?Communications'
  Source        = @{
    Type   = 'vendor'
    Latest = {
      param($Arch, $Installed)
      $r = (Invoke-RestMethod -Uri 'https://zoom.us/rest/download?os=win' -UseBasicParsing).result.downloadVO
      switch ($Arch) {
        'arm64' { $v = $r.zoomArm64.version; $path = 'arm64/' }
        'x64'   { $v = $r.zoomX64.version;   $path = 'x64/' }
        'x86'   { $v = $r.zoom.version;      $path = '' }
      }
      if (-not $v) { return $null }
      @{ Version = $v; Url = "https://cdn.zoom.us/prod/$v/${path}ZoomInstallerFull.msi" }
    }
  }
}
#endregion

# ----------------------------------------------------------------------------------------------
# Entry point. Always runs, unless the caller set $InstallomaticNoRun = $true before dot-sourcing
# this file (the tests do, to load the functions only).
if (-not (Get-Variable -Name InstallomaticNoRun -ValueOnly -ErrorAction SilentlyContinue)) {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference    = 'SilentlyContinue'   # Invoke-WebRequest crawls in PowerShell 5.1 with the progress bar on
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

  if ($ListLabels) {
    foreach ($k in ($script:ImLabels.Keys | Sort-Object)) { Write-Output ('{0,-16} {1} ({2})' -f $k, $script:ImLabels[$k].Name, $script:ImLabels[$k].Source.Type) }
    exit 0
  }
  $b = $PSBoundParameters
  $run = @{
    LabelName        = $(if ($b.ContainsKey('Label'))            { $Label }                    else { $DefaultLabel })
    ReportOnly       = $(if ($b.ContainsKey('ReportOnly'))       { [bool]$ReportOnly }         else { [bool]$DefaultReportOnly })
    InstallIfMissing = $(if ($b.ContainsKey('InstallIfMissing')) { [bool]$InstallIfMissing }   else { [bool]$DefaultInstallIfMissing })
    CloseRunning     = $(if ($b.ContainsKey('CloseRunning'))     { [bool]$CloseRunning }       else { [bool]$DefaultCloseRunning })
  }
  try {
    Invoke-Installomatic @run
  } catch {
    Write-Output "Error: $($_.Exception.Message)"
    $script:ImExitCode = 1
  }
  exit $script:ImExitCode
}
