# Deploying with Intune

> Not yet tested in production. The steps below follow how Intune runs Win32 apps; test on one
> device first.

Use a **Win32 app** (Intune Management Extension). It runs as SYSTEM.

## Package

1. Put `Installomatic.ps1` in a folder with a small `install.cmd`:
   ```bat
   @echo off
   "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Installomatic.ps1" -Label zoom -InstallIfMissing
   exit /b %ERRORLEVEL%
   ```
2. Wrap the folder with the Microsoft Win32 Content Prep Tool (`IntuneWinAppUtil.exe`), setup
   file `install.cmd`.

## App settings

- **Install command:** `install.cmd`
- **Uninstall command:** the vendor's own (Installomatic doesn't uninstall on purpose; it only
  uninstalls to swap architectures).
- **Install behavior:** System.
- **Return codes:** `0` success, `1` failed, `2` **retry** (app was open; Intune tries again later).
  `3010` isn't returned by Installomatic.
- **Detection rule:** a custom script is the most accurate, because it can check the architecture
  too. Example for Zoom (exit 0 with output = detected):
  ```powershell
  $exe = "$env:ProgramW6432\Zoom\bin\Zoom.exe"
  if (Test-Path $exe) { 'Detected' }
  ```
  A simple file-exists rule also works but won't notice a wrong-architecture install.

## Keeping it updated

A Win32 app with a detection rule installs once. To keep the app current, either let the app's own
updater run, or add a **Platform script / Remediation** that runs Installomatic daily (without
`-InstallIfMissing`), or use a [Scheduled Task](Scheduled-Task).

The Intune Management Extension on ARM64 may run PowerShell under emulation. That's fine:
Installomatic reads the CPU from WMI, which reports ARM64 even under emulation.
