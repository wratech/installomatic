# Installomatic

Install or update a Windows app, chosen by a **label**, in the build that matches the device's own CPU
(ARM64, x64 or x86), downloaded straight from the vendor. It is modelled on
[Installomator](https://github.com/Installomator/Installomator) for macOS.

> Status: early (0.1.0). Detection, planning and download checks are tested. Real installs have run
> only through the Firefox logic this was ported from; see "Tested" below.

## Why

Many deployment tools' package libraries treat Windows on ARM as x64. They install x64 (or 32-bit)
builds on ARM64 devices, or replace a native ARM64 install with an emulated one. Package catalogues
that do pick the right architecture can lag days behind vendor releases. Installomatic asks the vendor
itself for the newest build, with no third-party catalogue or module in between, picks the best architecture for the device, and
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
  # DeviceArchitectures = @{ arm64 = @('x86') }  # optional: exact builds for one kind of device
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
  Source        = @{ Type = 'github'; Repo = 'vendor/app'; Assets = @{ arm64 = '-arm64\.exe$'; x64 = '-x64\.exe$' } }
}
```

Path tokens: `{InstallDir}` (from the uninstall entry), `{ProgramFiles}`, `{ProgramFilesX86}`.

Uninstall order: an MSI entry's product code (`msiexec /x`), then the label's `Uninstall`, then the
entry's `QuietUninstallString`.

### Sources

| Type | Fields | Notes |
|---|---|---|
| `vendor` | `Latest = { param($Arch, $Installed) @{ Version = ...; Url = ...; Sha256 = ... } }` | The vendor's own version feed and download URL (e.g. Mozilla, Google). |
| `github` | `Repo`, `Assets` (arch = regex on the asset name) | The vendor's own GitHub releases. Version from the tag, SHA256 from GitHub's asset digest. Each pattern must match exactly one asset. |

Installomatic depends on no module and no third-party catalogue: each label talks to its vendor.
GitHub-based sources use the unauthenticated GitHub API (60 calls an hour per IP), so a large fleet
behind one address can hit that limit. `$UserAgent` at the top of the file sets the User-Agent sent to it.

When an MSI's download URL carries no version (Chrome), the engine reads the downloaded MSI's own
ProductVersion and judges the install against what was actually served.

### Current labels

| Label | Version from | arm64 build? | Check |
|---|---|---|---|
| `firefox` | Mozilla product-details | yes | signature, Mozilla Corporation |
| `googlechrome` | Google VersionHistory API (Stable, >= 50% rollout); MSI version read from the file | yes | signature, Google LLC |
| `zoom` | Zoom download API (separate x64 / ARM64 / 32-bit versions) | yes | signature, Zoom |
| `ringcentral` | RingCentral update feed (`latest.yml`), versioned MSIs | yes (x64 and ARM64 only) | signature, RingCentral |
| `citrixworkspace` | Citrix auto-update catalog, Current stream; versioned full installers | yes | signature, Citrix Systems |
| `adobeacrobat` | Adobe Reader products API | **no**: Adobe supports only the 32-bit build on ARM64, so ARM64 devices get 32-bit (an x64 install there is swapped back); x64 devices get 64-bit | signature, Adobe Inc. |
| `7zip` | 7-Zip's GitHub releases (`ip7z/7zip`) | yes | **SHA256 only**: 7-Zip installers are not signed |

Notes:
- `citrixworkspace` follows Citrix's own staged rollout, so it can trail the newest release on Citrix's
  website. A newer installed build counts as up to date.
- `adobeacrobat` installs the English (US) full installer. Same-architecture updates run the full
  installer over the old version (untested).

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
  ported from. Every other label's install, update and swap path is untested, and Citrix's exe
  detection paths are a best guess until checked on a device that has each build.
- With `Verify = 'sha256'` labels (unsigned vendors), the hash comes from the same place as the file,
  so it guards against corruption, not against a compromised release.

## License

To be decided before publishing.
