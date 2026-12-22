# Things that change the device. All of them throw on failure; output goes through Write-Output
# only (a tool like PDQ Connect may fail a step on anything written to the error stream).

function Save-ImInstaller {
  # Downloads to Folder and checks it before anything runs it. Publisher check needs a Valid
  # Authenticode signature whose subject matches the label's Publisher regex. The sha256 check
  # compares against the hash the vendor's release lists (weaker: it comes from the same place as the file).
  param([hashtable]$Label, $Release, [string]$Folder)
  $name = [Uri]::UnescapeDataString(([Uri]$Release.Url).Segments[-1])
  if (-not $name -or $name -eq '/') { $name = 'installer.' + $Label.Installer.Type }
  $file = Join-Path $Folder $name
  Write-Output "Downloading $($Release.Url)"
  Invoke-WebRequest -Uri $Release.Url -OutFile $file -UseBasicParsing
  Test-ImInstaller $Label $Release $file
  $script:ImDownloaded = $file
  $script:ImMsiVersion = if ($Label.Installer.Type -eq 'msi') { Get-ImMsiVersion $file }
}

function Get-ImMsiVersion {
  # ProductVersion straight from an .msi, without installing it. For vendors whose download URL
  # carries no version, this says what was actually served.
  param([string]$Path)
  try {
    $wi = New-Object -ComObject WindowsInstaller.Installer
    $db = $wi.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $wi, @($Path, 0))
    $view = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @("SELECT Value FROM Property WHERE Property='ProductVersion'"))
    [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
    $rec = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
    $v = if ($rec) { $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, 1) }
    [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($view)
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($db)
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wi)
    return [string]$v
  } catch { return $null }
}

function Test-ImInstaller {
  param([hashtable]$Label, $Release, [string]$File)
  $checked = $false
  if ($Label.Verify -eq 'sha256' -or $Label.Sha256Check) {
    if (-not $Release.Sha256) { throw 'The label wants a sha256 check, but the source gave no hash.' }
    $h = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash
    if ($h -ne $Release.Sha256.ToUpper()) { throw "Installer hash mismatch: got $h, source says $($Release.Sha256)." }
    Write-Output "SHA256 matches the source ($h). Note: checked against the vendor's published hash, not a signature."
    $checked = $true
  }
  if ($Label.Publisher) {
    $sig = Get-AuthenticodeSignature -FilePath $File
    $subject = if ($sig.SignerCertificate) { $sig.SignerCertificate.Subject } else { '' }
    if ($sig.Status -ne 'Valid' -or $subject -notmatch $Label.Publisher) {
      throw "Installer signature not trusted: $($sig.Status) / '$subject' (expected a Valid signature matching '$($Label.Publisher)')."
    }
    Write-Output "Signature Valid: $subject"
    $checked = $true
  }
  if (-not $checked) { throw 'The label has neither Publisher nor Verify = sha256; refusing to run an unchecked installer.' }
}

function Invoke-ImProcess {
  param([string]$FilePath, [string]$Arguments)
  Write-Output "Running: `"$FilePath`" $Arguments"
  # Waits for this process only. Start-Process -Wait also waits for everything the process leaves
  # behind, so an installer that starts the app's background processes would never return.
  $start = @{ FilePath = $FilePath; PassThru = $true; WindowStyle = 'Hidden' }
  if ($Arguments) { $start.ArgumentList = $Arguments }
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $p = Start-Process @start
  $null = $p.Handle      # without this, PowerShell 5.1 can lose the exit code
  if (-not $p.WaitForExit([int]($script:ImProcessMinutes * 60000))) {
    $script:ImKeepWork = $true
    throw "'$(Split-Path $FilePath -Leaf)' was still running after $script:ImProcessMinutes minutes. It was left running."
  }
  $script:ImLastExitCode = $p.ExitCode
  Write-Output ("Exit code: {0} (after {1:n0}s)" -f $p.ExitCode, $clock.Elapsed.TotalSeconds)
}

function Get-ImUninstallCommand {
  # Order: the entry's own MSI product code; the label's Uninstall; the entry's QuietUninstallString.
  param([hashtable]$Label, $Installed)
  $e = $Installed.Entry
  if ($e.WindowsInstaller -eq 1 -and $e.KeyName -match '^\{[0-9A-Fa-f-]+\}$') {
    return @{ Exe = "$env:windir\System32\msiexec.exe"; Args = "/x $($e.KeyName) /qn /norestart" }
  }
  $u = $Label.Uninstall
  if ($u) {
    if ($u.Command) { $exe = Expand-ImPath $u.Command $Installed.InstallDir; return @{ Exe = $exe; Args = [string]$u.Args } }
    if ($u.UseUninstallString -and $e.UninstallString) {
      $c = Split-ImCommandLine $e.UninstallString
      return @{ Exe = $c.Exe; Args = (($c.Args + ' ' + [string]$u.Args).Trim()) }
    }
  }
  if ($e.QuietUninstallString) { return Split-ImCommandLine $e.QuietUninstallString }
  throw "No silent uninstall known for '$($e.DisplayName)'. Add an Uninstall entry to the label."
}

function Invoke-ImUninstall {
  param([hashtable]$Label, $Installed, [string]$Marker)
  $cmd = Get-ImUninstallCommand $Label $Installed
  if (-not (Test-Path -LiteralPath $cmd.Exe)) { throw "Uninstaller not found: $($cmd.Exe)" }
  New-Item -ItemType Directory -Path (Split-Path $Marker) -Force | Out-Null
  Set-Content -LiteralPath $Marker -Encoding Ascii -Value ('{0:u} uninstalling {1} {2} ({3})' -f (Get-Date), $Installed.Entry.DisplayName, $Installed.Version, $Installed.Arch)
  Write-Output "Uninstalling $($Installed.Entry.DisplayName) $($Installed.Version) ($($Installed.Arch))."
  Invoke-ImProcess $cmd.Exe $cmd.Args
  # Some uninstallers hand off to a copy of themselves in TEMP, so wait for the exe to go.
  $deadline = (Get-Date).AddMinutes(5)
  while ((Test-Path -LiteralPath $Installed.Exe) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 3 }
  if (Test-Path -LiteralPath $Installed.Exe) { throw "Uninstall didn't finish within 5 minutes ($($Installed.Exe) is still there)." }
  Start-Sleep -Seconds 5
}

function Invoke-ImInstall {
  param([hashtable]$Label, [string]$File)
  $i = $Label.Installer
  $extra = [string]$i.Args
  switch ($i.Type) {
    'msi'  { Invoke-ImProcess "$env:windir\System32\msiexec.exe" ("/i `"$File`" /qn /norestart $extra").Trim() }
    'nsis' { Invoke-ImProcess $File ("/S $extra").Trim() }
    'inno' { Invoke-ImProcess $File ("/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- $extra").Trim() }
    'exe'  { if (-not $extra) { throw "Installer type 'exe' needs Installer.Args." }; Invoke-ImProcess $File $extra }
    default { throw "Unknown installer type '$($i.Type)'." }
  }
}
