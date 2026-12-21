# Where the latest release comes from. Each source returns, for one architecture, either $null
# (no build for it) or: Arch, Version (string), Url, Sha256 (optional).

$script:ImEvergreenApi   = 'https://evergreen-api.stealthpuppy.com/app/'
$script:ImEvergreenCache = @{}

function Get-ImEvergreenRows {
  # Aaron Parker's Evergreen, through its hosted API (plain HTTPS JSON, no module needed).
  # If the API fails and the Evergreen module is installed, uses the module instead.
  param([string]$App)
  if ($script:ImEvergreenCache.ContainsKey($App)) { return $script:ImEvergreenCache[$App] }   # unrolled by return
  try {
    $rows = Invoke-RestMethod -Uri ($script:ImEvergreenApi + $App) -UserAgent $script:ImUserAgent -UseBasicParsing
  } catch {
    $apiError = $_.Exception.Message
    if (Get-Command Get-EvergreenApp -ErrorAction SilentlyContinue) {
      $rows = Get-EvergreenApp -Name $App 6>$null
    } else {
      throw "Evergreen API failed for '$App': $apiError"
    }
  }
  # PowerShell 5.1's Invoke-RestMethod hands back a JSON array as one object: unroll it.
  $rows = @($rows | ForEach-Object { $_ })
  $script:ImEvergreenCache[$App] = $rows
  $rows
}

function Get-ImEvergreenRelease {
  param([hashtable]$Source, [string]$Arch)
  $map = @{ arm64 = 'arm64'; x64 = 'x64'; x86 = 'x86' }
  if ($Source.ArchMap) { foreach ($k in $Source.ArchMap.Keys) { $map[$k] = $Source.ArchMap[$k] } }
  $want = $map[$Arch]; if (-not $want) { return $null }
  $rows = @(Get-ImEvergreenRows $Source.App | Where-Object { $_.Architecture -eq $want })
  if ($Source.Filter) {
    foreach ($k in $Source.Filter.Keys) { $v = $Source.Filter[$k]; $rows = @($rows | Where-Object { [string]$_.$k -eq [string]$v }) }
  }
  if ($Source.UriMatch) { $rows = @($rows | Where-Object { $_.URI -match $Source.UriMatch }) }
  if ($rows.Count -eq 0) { return $null }
  if ($rows.Count -gt 1) {
    throw ("Evergreen '{0}' filter matched {1} rows for {2}; the label must narrow it to one: {3}" -f $Source.App, $rows.Count, $Arch, (($rows | ForEach-Object { $_.URI }) -join ' '))
  }
  $r = $rows[0]
  [pscustomobject]@{ Arch = $Arch; Version = [string]$r.Version; Url = [string]$r.URI; Sha256 = [string]$r.Sha256 }
}

function Get-ImWingetRelease {
  # Reads the newest manifest for a package from the public winget-pkgs repository on GitHub.
  # Note: the GitHub API allows 60 unauthenticated calls an hour per IP, and winget lags vendors.
  param([hashtable]$Source, [string]$Arch)
  $id = $Source.Id
  $path = 'manifests/' + $id.Substring(0, 1).ToLower() + '/' + $id.Replace('.', '/')
  $key = "winget|$id"
  if (-not $script:ImEvergreenCache.ContainsKey($key)) {
    $dirs = @(Invoke-RestMethod -Uri "https://api.github.com/repos/microsoft/winget-pkgs/contents/$path" -UserAgent $script:ImUserAgent -UseBasicParsing | ForEach-Object { $_ })
    $best = $dirs | Where-Object { $_.type -eq 'dir' -and (ConvertTo-ImVersion $_.name) } |
      Sort-Object { ConvertTo-ImVersion $_.name } -Descending | Select-Object -First 1
    if (-not $best) { throw "No winget manifest versions found for $id." }
    $yaml = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/microsoft/winget-pkgs/master/$path/$($best.name)/$id.installer.yaml" -UserAgent $script:ImUserAgent -UseBasicParsing
    $script:ImEvergreenCache[$key] = @{ Version = $best.name; Installers = (ConvertFrom-ImWingetYaml $yaml) }
  }
  $m = $script:ImEvergreenCache[$key]
  $scope = if ($Source.Scope) { $Source.Scope } else { 'machine' }
  $hit = @($m.Installers | Where-Object { $_.Architecture -eq $Arch -and (-not $_.Scope -or $_.Scope -eq $scope) })
  if ($Source.InstallerType) { $hit = @($hit | Where-Object { $_.InstallerType -eq $Source.InstallerType }) }
  if (-not $hit) { return $null }
  [pscustomobject]@{ Arch = $Arch; Version = $m.Version; Url = $hit[0].InstallerUrl; Sha256 = $hit[0].InstallerSha256 }
}

function ConvertFrom-ImWingetYaml {
  # Just enough YAML for winget installer manifests: top-level defaults plus the Installers list.
  param([string]$Yaml)
  $top = @{}; $list = @(); $cur = $null; $inInstallers = $false
  foreach ($line in ($Yaml -split "`r?`n")) {
    if ($line -match '^\s*#' -or -not $line.Trim()) { continue }
    if ($line -match '^Installers:\s*$') { $inInstallers = $true; continue }
    if ($line -match '^(\w+):\s*(.*)$') { $inInstallers = $false; $top[$Matches[1]] = $Matches[2].Trim(); continue }
    if (-not $inInstallers) { continue }
    if ($line -match '^-\s+(\w+):\s*(.*)$') { if ($cur) { $list += $cur }; $cur = @{}; $cur[$Matches[1]] = $Matches[2].Trim(); continue }
    if ($line -match '^\s{2}(\w+):\s*(.*)$' -and $cur) { $cur[$Matches[1]] = $Matches[2].Trim() }
  }
  if ($cur) { $list += $cur }
  foreach ($i in $list) {
    foreach ($f in 'Scope', 'InstallerType') { if (-not $i[$f] -and $top[$f]) { $i[$f] = $top[$f] } }
    [pscustomobject]$i
  }
}

function Get-ImRelease {
  param([hashtable]$Label, [string]$Arch, $Installed)
  $s = $Label.Source
  switch ($s.Type) {
    'evergreen' { return Get-ImEvergreenRelease $s $Arch }
    'winget'    { return Get-ImWingetRelease $s $Arch }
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
