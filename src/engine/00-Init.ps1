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
