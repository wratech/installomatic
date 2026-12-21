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
