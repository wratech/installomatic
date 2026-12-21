<#
.SYNOPSIS
  Glues src/ and labels/ into dist/Installomatic.ps1, then checks it is pure ASCII and parses.
  Run with Windows PowerShell 5.1:  powershell.exe -NoProfile -File .\build.ps1
#>
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$out  = Join-Path $root 'dist\Installomatic.ps1'

function Read-Part([string]$Path) {
  $bytes = [IO.File]::ReadAllBytes($Path)
  for ($i = 0; $i -lt $bytes.Length; $i++) {
    if ($bytes[$i] -gt 0x7F) { throw "Non-ASCII byte 0x{0:X2} at offset {1} in {2}" -f $bytes[$i], $i, $Path }
  }
  [Text.Encoding]::ASCII.GetString($bytes).TrimEnd()
}

$sb = New-Object Text.StringBuilder
[void]$sb.AppendLine((Read-Part (Join-Path $root 'src\header.ps1')))
foreach ($f in Get-ChildItem (Join-Path $root 'src\engine') -Filter *.ps1 | Sort-Object Name) {
  [void]$sb.AppendLine('').AppendLine("#region engine/$($f.Name)").AppendLine((Read-Part $f.FullName)).AppendLine('#endregion')
}
[void]$sb.AppendLine('').AppendLine('#region labels')
foreach ($f in Get-ChildItem (Join-Path $root 'labels') -Filter *.ps1 | Sort-Object Name) {
  $name = $f.BaseName.ToLower()
  if ($name -notmatch '^[a-z0-9][a-z0-9._-]*$') { throw "Bad label file name: $($f.Name)" }
  [void]$sb.AppendLine("`$script:ImLabels['$name'] = $(Read-Part $f.FullName)")
}
[void]$sb.AppendLine('#endregion')
[void]$sb.AppendLine((Read-Part (Join-Path $root 'src\footer.ps1')))

$text = $sb.ToString() -replace "`r?`n", "`r`n"
New-Item -ItemType Directory -Path (Split-Path $out) -Force | Out-Null
[IO.File]::WriteAllText($out, $text, (New-Object Text.ASCIIEncoding))

$tokens = $null; $errors = $null
[void][Management.Automation.Language.Parser]::ParseFile($out, [ref]$tokens, [ref]$errors)
if ($errors) { $errors | ForEach-Object { Write-Output "Parse error: $($_.Message) at line $($_.Extent.StartLineNumber)" }; exit 1 }
Write-Output ("Built {0} ({1} lines, PowerShell {2} parser: OK)" -f $out, ($text -split "`r`n").Count, $PSVersionTable.PSVersion)
