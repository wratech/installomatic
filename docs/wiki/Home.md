# Installomatic

Installomatic installs or updates Windows apps in the build that matches each device's CPU
(**ARM64**, **x64** or **x86**), downloaded straight from the vendor. You pick an app by **label**
(`firefox`, `zoom`, ...). It is one PowerShell file, modelled on
[Installomator](https://github.com/Installomator/Installomator) for macOS.

## Why it exists

Many deployment tools' package libraries treat Windows on ARM as x64: they put x64 or 32-bit builds
on ARM64 laptops, or replace a native ARM64 install with an emulated one. Installomatic asks the
vendor for the newest build, chooses the right architecture for the device, checks the download's
signature, and confirms the result on disk.

## Start here

| I want to... | Read |
|---|---|
| Try it on one PC | [Getting Started](Getting-Started) |
| Deploy it with PDQ Connect | [Deploying with PDQ Connect](Deploying-with-PDQ-Connect) |
| Deploy it with Intune | [Deploying with Intune](Deploying-with-Intune) |
| Run it on a schedule without a tool | [Scheduled Task](Scheduled-Task) |
| See which apps it supports | [Labels](Labels) |
| Understand what a run does | [How It Works](How-It-Works) |
| Read its output and exit codes | [Output and Exit Codes](Output-and-Exit-Codes) |
| Fix a problem | [Troubleshooting](Troubleshooting) |
| Add an app | [Writing a Label](Writing-a-Label) and [Sources](Sources) |
| Change the engine or run the tests | [Building and Testing](Building-and-Testing) |
| Quick answers | [FAQ](FAQ) |

## At a glance

```powershell
.\Installomatic.ps1 -Label firefox -ReportOnly      # what would it do? changes nothing
.\Installomatic.ps1 -Label firefox                  # update Firefox if it's installed
.\Installomatic.ps1 -Label zoom -InstallIfMissing   # install Zoom if missing, else update
.\Installomatic.ps1 -ListLabels
```

Exit codes: **0** done or nothing to do, **1** error, **2** skipped because the app is open.

> Status: 0.1.0, early. Detection, planning and download checks are tested on ARM64 hardware.
> One real install has run so far (a fresh ARM64 Citrix Workspace); no update or swap yet. See
> [Labels](Labels) for each app's status.
