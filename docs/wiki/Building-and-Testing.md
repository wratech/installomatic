# Building and Testing

## Layout

```
src/header.ps1          parameters and the top-of-file settings
src/engine/*.ps1        the engine, in file-name order (00-Init ... 90-Main)
src/footer.ps1          entry point
labels/*.ps1            one hashtable per app
build.ps1               glues it all into dist/Installomatic.ps1
dist/Installomatic.ps1  the deployable file (built; don't edit by hand)
tests/                  test suite
docs/wiki/              these wiki pages (source of truth; published to the GitHub wiki)
```

| Engine file | What's in it |
|---|---|
| `00-Init.ps1` | Run-wide state, version, User-Agent |
| `10-Util.ps1` | Version normaliser, PE machine type, file version, path tokens |
| `20-Device.ps1` | CPU from WMI, architecture preference order |
| `30-Installed.ps1` | Uninstall entries (both registry views), install dir, installed exe |
| `40-Sources.ps1` | `vendor` and `github` sources, target build selection |
| `50-Plan.ps1` | The plan: a pure function with no I/O |
| `60-Actions.ps1` | Download and verify, uninstall, install |
| `90-Main.ps1` | One run, start to finish |

## Build

Use Windows PowerShell 5.1:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

The build refuses any non-ASCII byte (PowerShell 5.1 misreads UTF-8 without a BOM) and checks the
result parses with the 5.1 parser. Commit `dist/Installomatic.ps1` with your change.

## Test

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Installomatic.ps1                 # everything
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Installomatic.ps1 -SkipDownloads  # no installer downloads
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Installomatic.ps1 -SkipNetwork    # offline: unit tests only
```

To save time, run the three parts side by side in separate windows: `-Part Unit`, `-Part Labels` and
`-Part Downloads`.

The tests **never install anything**. They cover:

- the version normaliser and the planner (every plan, including swaps on ARM64 and x64);
- for **every label**: the real state of this device; simulated x64 device, newer release, not
  installed, and wrong-architecture install, all report-only;
- every label's download URL for every architecture (HTTP HEAD);
- downloading the ARM64 installers to a temp folder and checking signature or hash, plus a wrong
  publisher and a wrong hash being refused;
- exit 2 when the app is open, without downloading;
- full runs with a fake label and fake actions: install, update, swap, failed install, and finishing a
  swap that failed last time;
- waiting for an installer without waiting for what it leaves running;
- the uninstall command each label would use for what's actually installed.

To load the functions without running anything (as the tests do), set `$InstallomaticNoRun = $true`
before dot-sourcing `dist\Installomatic.ps1`.

## Releasing

1. Bump `$script:ImVersion` in `src/engine/00-Init.ps1`.
2. Build, run the full tests, commit `dist/`.
3. Tag `vX.Y.Z` and attach `dist/Installomatic.ps1` to a GitHub release.

## Wiki

The wiki is published from `docs/wiki/`. Edit pages there in a pull request, then publish:

```powershell
git clone https://github.com/wratech/installomatic.wiki.git $env:TEMP\im-wiki
Copy-Item .\docs\wiki\*.md $env:TEMP\im-wiki -Force
git -C $env:TEMP\im-wiki add -A; git -C $env:TEMP\im-wiki commit -m "Sync wiki"; git -C $env:TEMP\im-wiki push
```
