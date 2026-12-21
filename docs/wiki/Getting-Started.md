# Getting Started

## Requirements

- Windows 10 or 11, ARM64, x64 or x86.
- Windows PowerShell 5.1 (built in). PowerShell 7 isn't needed.
- Run as **SYSTEM or a local administrator** for real installs. `-ReportOnly` works as any user.
- Outbound HTTPS to the vendors of the apps you use (see [Labels](Labels)) and, for GitHub-based
  labels, to `api.github.com` and `github.com`.

Nothing else: no modules, no PowerShell Gallery, no winget, no package catalogue.

## 1. Get the file

Download **`dist/Installomatic.ps1`** from this repository. That single file is all you deploy.
Don't edit `dist/` in the repo; it is built from `src/` and `labels/` (see
[Building and Testing](Building-and-Testing)).

If Windows blocks the downloaded file, unblock it once:

```powershell
Unblock-File .\Installomatic.ps1
```

## 2. See what it would do

Always start with `-ReportOnly`. It reads the device, the installed app and the vendor's latest
version, prints a plan, and changes nothing.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Installomatic.ps1 -Label firefox -ReportOnly
```

Example output on an ARM64 laptop with the wrong Firefox:

```
Firefox: device arm64. Installed: 162.0.2.0 (x64). Latest: 162.0.2 (arm64, from vendor).
Plan: replace the x64 build with arm64 162.0.2 (uninstall first). Processes open: 0.
Report only: nothing changed.
```

## 3. Run it for real

From an elevated PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Installomatic.ps1 -Label firefox
```

## Parameters

| Parameter | Meaning |
|---|---|
| `-Label <name>` | The app. `-ListLabels` lists them. |
| `-ReportOnly` | Print the plan, change nothing. |
| `-InstallIfMissing` | Install the app if it isn't installed. Without it, a device without the app is left alone (exit 0). |
| `-CloseRunning` | If the app is open, close it and carry on. Without it, the run skips that device (exit 2). |
| `-ListLabels` | List the labels in this build. |

## Settings at the top of the file

Some tools (PDQ Connect, for one) can't pass parameters easily. Instead, edit these lines near the
top of your copy:

```powershell
$DefaultLabel            = 'firefox'
$DefaultReportOnly       = $false
$DefaultInstallIfMissing = $false
$DefaultCloseRunning     = $false
$UserAgent               = ''        # sent to the GitHub API; default 'Installomatic/<version>'
```

A parameter given on the command line always wins over these.

## Next

- Deploy it: [PDQ Connect](Deploying-with-PDQ-Connect), [Intune](Deploying-with-Intune),
  [Scheduled Task](Scheduled-Task).
- Understand the output: [Output and Exit Codes](Output-and-Exit-Codes).
