# Sources

A label's `Source` says where the latest version and download come from. There are two kinds.
Installomatic deliberately has no catalogue sources (winget, Evergreen, Chocolatey): every label
talks to its vendor.

## `vendor`

A small scriptblock that asks the vendor and returns the version and URL for one architecture.

```powershell
Source = @{
  Type   = 'vendor'
  Latest = {
    param($Arch, $Installed)   # $Arch: 'arm64' | 'x64' | 'x86'; $Installed: what's on the device now
    $v = (Invoke-RestMethod -Uri 'https://example.com/api/latest' -UseBasicParsing).version
    $os = @{ arm64 = 'arm64'; x64 = 'x64'; x86 = 'x86' }[$Arch]
    @{ Version = $v; Url = "https://download.example.com/$v/$os/setup.msi" }   # optional: Sha256 = '...'
  }
}
```

- Return `$null` for an architecture the vendor doesn't offer; the next acceptable build is tried.
- Keep it to a few lines. Use `-UseBasicParsing`; PowerShell 5.1.
- `$Installed.Entry.DisplayName` is there for details like the installed language (Firefox uses it).
- Helpers you can call: `ConvertTo-ImVersion` (normalises `26.06`, `153.9.0esr`, `163.0b7`).

Examples in this repo: `firefox` (Mozilla product-details), `googlechrome` (Google VersionHistory),
`zoom` (Zoom download API), `ringcentral` (Electron `latest.yml`), `citrixworkspace` (Citrix
auto-update XML catalog), `adobeacrobat` (Adobe products API).

## `github`

For vendors who publish installers as GitHub release assets. No code needed.

```powershell
Source = @{
  Type   = 'github'
  Repo   = 'ip7z/7zip'
  Assets = @{ arm64 = '^7z\d+-arm64\.exe$'; x64 = '^7z\d+-x64\.exe$'; x86 = '^7z\d+\.exe$' }
}
```

- Uses the **latest** non-pre-release release. Version = the tag, minus a leading `v`.
- Each `Assets` regex must match **exactly one** asset name, or the run fails (so a new extra file
  can't silently change what's installed).
- `Sha256` comes from GitHub's asset digest, so `Verify = 'sha256'` works for unsigned installers.
- Uses the unauthenticated GitHub API: 60 requests an hour per public IP. `$UserAgent` at the top
  of the file sets the User-Agent.
