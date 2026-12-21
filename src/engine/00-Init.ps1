# Run-wide state.
$script:ImVersion      = '0.1.0'
$script:ImUserAgent    = if ($UserAgent) { $UserAgent } else { "Installomatic/$script:ImVersion" }
$script:ImLabels       = [ordered]@{}
$script:ImExitCode     = 1
$script:ImLastExitCode = $null
$script:ImDownloaded   = $null
$script:ImMsiVersion   = $null
