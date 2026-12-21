# Contributing

Thanks for helping. New labels are the most useful contribution.

Installomatic is licensed under the [Apache License 2.0](LICENSE). By contributing, you agree that
your contributions are licensed under it too.

## Adding or fixing a label

1. Read [Writing a Label](docs/wiki/Writing-a-Label.md) and [Sources](docs/wiki/Sources.md).
2. Add `labels/<name>.ps1` (lower case; the file name is the label name).
3. Version and download must come from the **vendor** (its API, update feed, CDN, or its own GitHub
   releases). No winget, Evergreen, Chocolatey or other catalogues.
4. Use `Publisher` (signature check) whenever the vendor signs its installers. Use
   `Verify = 'sha256'` only for vendors that don't.
5. Check what the vendor supports on ARM64. If only an emulated build is supported, use
   `DeviceArchitectures` and cite the vendor's statement in a comment.
6. Build and test:
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\dist\Installomatic.ps1 -Label <name> -ReportOnly
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Installomatic.ps1
   ```
7. Add the label to `docs/wiki/Labels.md` and the table in `README.md`.
8. In the pull request, say which architectures you tested on and whether a real install ran.

## Engine changes

- Windows PowerShell 5.1 only; no modules.
- **ASCII only** in every file (the build refuses anything else).
- Output with `Write-Output` only; never write to the error stream.
- Keep `Get-ImPlan` free of I/O so it stays testable.
- Commit the rebuilt `dist/Installomatic.ps1` with your change.

## Never commit

Organisation-specific details: device or user names, internal URLs, deployment-tool IDs,
credentials.
