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

function Get-ImWingetRelease {
  # Reads the newest manifest for a package from the public winget-pkgs repository on GitHub.
  # Note: the GitHub API allows 60 unauthenticated calls an hour per IP, and winget lags vendors.
  param([hashtable]$Source, [string]$Arch)
  $id = $Source.Id
  $path = 'manifests/' + $id.Substring(0, 1).ToLower() + '/' + $id.Replace('.', '/')
  $key = "winget|$id"
  if (-not $script:ImSourceCache.ContainsKey($key)) {
    $dirs = @(Invoke-RestMethod -Uri "https://api.github.com/repos/microsoft/winget-pkgs/contents/$path" -UserAgent $script:ImUserAgent -UseBasicParsing | ForEach-Object { $_ })
    $best = $dirs | Where-Object { $_.type -eq 'dir' -and (ConvertTo-ImVersion $_.name) } |
      Sort-Object { ConvertTo-ImVersion $_.name } -Descending | Select-Object -First 1
    if (-not $best) { throw "No winget manifest versions found for $id." }
    $yaml = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/microsoft/winget-pkgs/master/$path/$($best.name)/$id.installer.yaml" -UserAgent $script:ImUserAgent -UseBasicParsing
    $script:ImSourceCache[$key] = @{ Version = $best.name; Installers = (ConvertFrom-ImWingetYaml $yaml) }
  }
  $m = $script:ImSourceCache[$key]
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
    'github'    { return Get-ImGitHubRelease $s $Arch }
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
