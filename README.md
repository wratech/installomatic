# Installomatic

**Install or update Windows apps in the build that matches each device's CPU (ARM64, x64 or x86),
straight from the vendor.** One PowerShell file, apps chosen by label. Modelled on
[Installomator](https://github.com/Installomator/Installomator) for macOS.

```powershell
.\Installomatic.ps1 -Label firefox -ReportOnly      # what would it do? changes nothing
.\Installomatic.ps1 -Label firefox                  # update if installed
.\Installomatic.ps1 -Label zoom -InstallIfMissing   # install if missing, else update
.\Installomatic.ps1 -ListLabels
```

Exit codes: **0** done or nothing to do, **1** error, **2** skipped because the app is open.

## Why

Deployment tools' package libraries often treat Windows on ARM as x64. They put x64 or 32-bit
builds on ARM64 laptops, or replace a native ARM64 install with an emulated one. Installomatic:

- reads the real CPU from WMI (correct even when PowerShell itself runs emulated);
- judges what's installed by the **exe on disk** (its PE machine type and version), not the
  registry or install path;
- gets the newest version and download from the **vendor itself**: no winget, no catalogue, no
  modules;
- installs only a download with a **valid signature from the expected publisher** (or the
  vendor's SHA256, for the few vendors that don't sign);
- swaps a wrong-architecture install safely, skips devices where the app is open, and passes or
  fails on what's on disk afterwards.

## Apps

| Label | App | ARM64 |
|---|---|---|
| `firefox` | Mozilla Firefox | native |
| `googlechrome` | Google Chrome | native |
| `zoom` | Zoom Workplace | native |
| `ringcentral` | RingCentral | native |
| `citrixworkspace` | Citrix Workspace app | native (new installs and updates; won't change an existing install's architecture) |
| `adobeacrobat` | Adobe Acrobat / Reader | 32-bit (Adobe supports only x86 on ARM) |
| `7zip` | 7-Zip | native |

Details and each label's test status: [Labels](https://github.com/wratech/installomatic/wiki/Labels).

## Get started

1. Download [`dist/Installomatic.ps1`](dist/Installomatic.ps1). It's the only file you deploy.
2. Run it with `-ReportOnly` on a test device:
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Installomatic.ps1 -Label firefox -ReportOnly
   ```
3. Deploy it as SYSTEM with your tool of choice. Tools that can't pass parameters can set
   `$DefaultLabel` and friends at the top of the file.

Requires Windows 10/11 and Windows PowerShell 5.1. Nothing else.

## Documentation

The **[wiki](https://github.com/wratech/installomatic/wiki)** has everything:

- [Getting Started](https://github.com/wratech/installomatic/wiki/Getting-Started)
- Deploying with [PDQ Connect](https://github.com/wratech/installomatic/wiki/Deploying-with-PDQ-Connect),
  [Intune](https://github.com/wratech/installomatic/wiki/Deploying-with-Intune) or a
  [Scheduled Task](https://github.com/wratech/installomatic/wiki/Scheduled-Task)
- [How It Works](https://github.com/wratech/installomatic/wiki/How-It-Works) and
  [Output and Exit Codes](https://github.com/wratech/installomatic/wiki/Output-and-Exit-Codes)
- [Troubleshooting](https://github.com/wratech/installomatic/wiki/Troubleshooting) and
  [FAQ](https://github.com/wratech/installomatic/wiki/FAQ)
- [Writing a Label](https://github.com/wratech/installomatic/wiki/Writing-a-Label),
  [Sources](https://github.com/wratech/installomatic/wiki/Sources),
  [Building and Testing](https://github.com/wratech/installomatic/wiki/Building-and-Testing)

The same pages are in [`docs/wiki/`](docs/wiki/) in this repository.

## Status

Version 0.1.0, early. Detection, planning, version lookups and download verification are tested on
ARM64 hardware for every label. **One real install has run so far:** a fresh ARM64 Citrix Workspace (2603)
through PDQ Connect. No update or architecture swap has run through Installomatic yet, though the script the
`firefox` label was ported from has done both. Test on one device before rolling out.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). New labels are welcome.

## License

[Apache License 2.0](LICENSE).
