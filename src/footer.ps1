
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
