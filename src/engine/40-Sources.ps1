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
