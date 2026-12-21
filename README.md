# Installomatic

Install or update a Windows app, chosen by a **label**, in the build that matches the device's own CPU
(ARM64, x64 or x86), downloaded straight from the vendor. It is modelled on
[Installomator](https://github.com/Installomator/Installomator) for macOS.

> Status: early (0.1.0). Detection, planning and download checks are tested. Real installs have run
> only through the Firefox logic this was ported from; see "Tested" below.

## Why

Many deployment tools' package libraries treat Windows on ARM as x64. They install x64 (or 32-bit)
builds on ARM64 devices, or replace a native ARM64 install with an emulated one. winget picks the right
architecture, but its manifests can lag days behind vendor releases. Installomatic asks the vendor (or
a source that tracks the vendor) for the newest build, picks the best architecture for the device, and
checks the result on disk.

## Use

One file, `dist/Installomatic.ps1`, for Windows PowerShell 5.1, run as SYSTEM or an admin:

```powershell
.\Installomatic.ps1 -Label firefox -ReportOnly          # say what would happen, change nothing
.\Installomatic.ps1 -Label firefox                      # update if installed; else do nothing
.\Installomatic.ps1 -Label 7zip -InstallIfMissing       # also install where missing
.\Installomatic.ps1 -Label googlechrome -CloseRunning   # close the app instead of skipping
.\Installomatic.ps1 -ListLabels
```

Tools that can't pass arguments (for example a PDQ Connect PowerShell step) can set the variables at
the top of the file instead (`$DefaultLabel`, `$DefaultReportOnly`, ...). Command-line parameters win.

| Exit code | Meaning |
|---|---|
| 0 | Done, already up to date, or nothing to do (e.g. not installed) |
| 1 | Error |
| 2 | Skipped: the app is open (use `-CloseRunning` to close it) |

All output goes to the success stream (`Write-Output`). Some tools fail a step on anything written to
the error stream.

## What it does

1. **Device architecture** from `Win32_Processor.Architecture` (12 ARM64, 9 x64, 0 x86). This stays
   correct when PowerShell itself runs emulated, where `PROCESSOR_ARCHITECTURE` does not.
2. **Installed app** found by the uninstall entry's `DisplayName` (both registry views), then judged by
   the **exe on disk**: its PE machine type and file version. Registry location and install folder
   say nothing reliable about architecture (some native ARM64 MSIs register under `WOW6432Node`).
3. **Latest release** from the label's source, for the best architecture the source offers, in order:
   ARM64 device: arm64, x64, x86. x64 device: x64, x86. x86 device: x86. An app with no ARM64 build is
   installed as x64 on ARM64 and is not swapped back and forth. A native build that is already
   installed is kept even if the source offers only an emulated one.
4. **Plan**: nothing / install / update / repair / swap. `-ReportOnly` stops here.
5. If the app is open, **skip with exit 2** (or close it with `-CloseRunning`).
6. **Download** to a temp folder and **verify**: a Valid Authenticode signature from the label's
   publisher, or (for unsigned vendors) the SHA256 from the source.
7. **Wrong architecture**: uninstall first. A marker `C:\ProgramData\Installomatic\<label>.swap-pending`
   is written before the uninstall and removed when the new build checks out. If the reinstall fails,
   the output says loudly that the device may now have no copy, and the next run reinstalls it even
   without `-InstallIfMissing`.
8. **Install** silently, then **pass or fail on what's on disk**: the exe must be the target
   architecture and at least the latest version.

## Labels

Each `labels/<name>.ps1` returns one hashtable. It is data; code is allowed only in a `vendor`
source's `Latest` scriptblock, and should be rare.

```powershell
@{
  Name          = 'Google Chrome'
  Processes     = @('chrome')                    # process names to check (no .exe)
  Architectures = @('arm64', 'x64', 'x86')        # builds this label may install
  Detect        = @{
    DisplayName  = '^Google Chrome$'             # regex on the uninstall entry
    Exclude      = ''                            # optional regex to skip entries
    Exe          = @('{InstallDir}\chrome.exe', '{ProgramFiles}\Google\Chrome\Application\chrome.exe')
    VersionField = 'ProductVersion'              # or FileVersion
  }
  Installer     = @{ Type = 'msi'; Args = '' }   # msi | nsis | inno | exe (exe needs Args)
  Uninstall     = @{ UseUninstallString = $true; Args = '--force-uninstall' }   # or Command = '...'; Args = '...'
  Publisher     = 'O=Google LLC'                 # regex on the signer's subject
  # Verify      = 'sha256'                       # instead of Publisher, for unsigned installers
  Source        = @{ Type = 'evergreen'; App = 'GoogleChrome'; Filter = @{ Channel = 'Stable'; Type = 'msi' } }
}
```

Path tokens: `{InstallDir}` (from the uninstall entry), `{ProgramFiles}`, `{ProgramFilesX86}`.

Uninstall order: an MSI entry's product code (`msiexec /x`), then the label's `Uninstall`, then the
entry's `QuietUninstallString`.

### Sources

| Type | Fields | Notes |
|---|---|---|
| `evergreen` | `App`, `Filter` (property = value), `UriMatch` (regex), `ArchMap` | [Evergreen](https://github.com/EUCPilots/evergreen) by Aaron Parker, through its hosted API. The filters must leave exactly one row per architecture, or the run fails. |
| `winget` | `Id`, `Scope`, `InstallerType` | Reads the newest manifest in `microsoft/winget-pkgs` on GitHub. Picks the right architecture but can lag vendor releases by days. Unauthenticated GitHub API: 60 calls an hour per IP. |
| `vendor` | `Latest = { param($Arch, $Installed) @{ Version = ...; Url = ...; Sha256 = ... } }` | For vendors with their own version feed (e.g. Firefox). |

**Evergreen without the PowerShell Gallery.** The built file does not need the Evergreen module. It
calls the hosted Evergreen API (`https://evergreen-api.stealthpuppy.com/app/<App>`), which returns the
same rows as `Get-EvergreenApp`. The API needs a descriptive User-Agent; the default is
`Installomatic/<version>`, and `$UserAgent` at the top of the file overrides it. If the API fails and the
Evergreen module is installed, Installomatic uses the module instead.

### Current labels

| Label | Source | arm64 | Check |
|---|---|---|---|
| `firefox` | Mozilla (vendor) | yes | signature, Mozilla Corporation |
| `googlechrome` | Evergreen `GoogleChrome`, Stable MSI | yes | signature, Google LLC |
| `7zip` | Evergreen `7zip`, exe | yes | **SHA256 only**: 7-Zip installers are not signed |

## Build and test

```powershell
powershell.exe -NoProfile -File .\build.ps1                    # writes dist\Installomatic.ps1
powershell.exe -NoProfile -File .\tests\Test-Installomatic.ps1 # report-only; installs nothing
```

`build.ps1` concatenates `src/header.ps1`, `src/engine/*.ps1` (in name order), every label and
`src/footer.ps1`. It refuses any non-ASCII byte and checks that the result parses. The tests
dot-source the built file (which then runs nothing), fake the device, installed app or latest version,
and run every label report-only. They also download each arm64 installer to a temp folder and check
it, without running it.

## Known limits

- ARM64EC binaries report x64 in their PE header, so an app shipped as ARM64EC looks like x64.
- Per-user installs (HKCU) are not handled.
- Real installs, uninstalls and swaps have been run only through the Firefox script this engine was
  ported from. The Chrome and 7-Zip swap paths are untested.
- The hosted Evergreen API is a single third-party service. With publisher-signed labels, a
  compromised API could point at a different signed build but not at someone else's file. With
  `Verify = 'sha256'` labels, the hash comes from the same place as the URL.

## License

To be decided before publishing.
