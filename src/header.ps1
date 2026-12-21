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
$UserAgent               = ''        # sent to the Evergreen API; default 'Installomatic/<version>'.
                                     # A short 'YourOrg/Installomatic' style string is fine. No URLs or parentheses.
# ----------------------------------------------------------------------------------------------
