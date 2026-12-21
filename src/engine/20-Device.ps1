# What this device is.

function Get-ImDeviceArch {
  # WMI, because the host PowerShell may run emulated (x64 or x86 on ARM64), where
  # PROCESSOR_ARCHITECTURE lies. Win32_Processor.Architecture: 12 ARM64, 9 x64, 0 x86.
  if (-not [Environment]::Is64BitOperatingSystem) { return 'x86' }
  $cpu = [int](Get-CimInstance Win32_Processor | Select-Object -First 1).Architecture
  switch ($cpu) {
    12 { return 'arm64' }
    9  { return 'x64' }
    0  { return 'x86' }
    default { throw "Unsupported CPU architecture (Win32_Processor.Architecture=$cpu)." }
  }
}

function Get-ImArchPreference {
  # Best build first. An ARM64 device runs x64 and x86 under emulation, an x64 device runs x86.
  # PerDevice (a label's DeviceArchitectures) replaces the order for one kind of device, for vendors
  # that support only a specific build there (e.g. Adobe: only 32-bit Acrobat on ARM64).
  param([string]$DeviceArch, [string[]]$Allowed, [hashtable]$PerDevice)
  $order = switch ($DeviceArch) { 'arm64' { 'arm64', 'x64', 'x86' } 'x64' { 'x64', 'x86' } default { , 'x86' } }
  if ($PerDevice -and $PerDevice[$DeviceArch]) { $order = @($PerDevice[$DeviceArch]) }
  if ($Allowed) { $order = @($order | Where-Object { $Allowed -contains $_ }) }
  , @($order)
}
