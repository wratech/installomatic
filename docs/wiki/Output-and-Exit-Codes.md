# Output and Exit Codes

## Exit codes

| Code | Meaning | What to do |
|---|---|---|
| **0** | Done, already up to date, or nothing to do (e.g. not installed and no `-InstallIfMissing`) | Nothing |
| **1** | Error: no network, unknown label, untrusted download, install didn't check out, ... | Read the output; the installer's own code is on its `Exit code:` line |
| **2** | Skipped: the app was open | The next run tries again; or use `-CloseRunning` |

## Output

Everything goes to the success stream (`Write-Output`), never the error stream, because some tools
fail a step on anything written there. An illustrative run (a 32-bit Zoom swapped for ARM64):

```
Zoom Workplace: device arm64. Installed: 6.6.11.23272 (x86). Latest: 7.2.5.51704 (arm64, from vendor).
Plan: replace the x86 build with arm64 7.2.5.51704 (uninstall first). Processes open: 0.
Downloading https://cdn.zoom.us/prod/7.2.5.51704/arm64/ZoomInstallerFull.msi
Signature Valid: CN="Zoom Communications, Inc.", O="Zoom Communications, Inc.", ...
Uninstalling Zoom Workplace (32-bit) 6.6.11.23272 (x86).
Running: "C:\Windows\System32\msiexec.exe" /x {...} /qn /norestart
Exit code: 0 (after 20s)
Installing Zoom Workplace 7.2.5.51704 (arm64).
Running: "C:\Windows\System32\msiexec.exe" /i "C:\Windows\Temp\Installomatic-1a2b3c4d\ZoomInstallerFull.msi" /qn /norestart ZoomAutoUpdate=1
Exit code: 0 (after 20s)
Installed: Zoom Workplace (ARM64) 7.2.5.51704 (arm64) at C:\Program Files\Zoom\bin\Zoom.exe.
```

### Line by line

- **`device`**: the CPU, from WMI.
- **`Installed`**: version and architecture of the exe on disk, `not installed`, or a note that the
  entry exists but the exe is missing.
- **`Latest`**: the vendor's version, the build chosen, and the source type.
- **`Plan`**: one of the plans in [How It Works](How-It-Works).
- **`Processes open`**: how many of the app's processes are running.
- **`Report only: nothing changed.`**: `-ReportOnly` ends here.

### Messages that need attention

| Message | Meaning |
|---|---|
| `... is open. Skipping; the next run will try again.` | Exit 2. |
| `Not supported: ...` | The vendor doesn't allow this change (see the label's `Block`). Nothing was changed. Exit 1. |
| `Installer signature not trusted: ...` | The download isn't signed by the expected publisher. Nothing was installed. |
| `Installer hash mismatch` | SHA256 check failed. Nothing was installed. |
| `THIS DEVICE MAY HAVE NO <APP> NOW` | A swap uninstalled the old build and the new one didn't check out. The next run reinstalls it. |
| `... was still running after 45 minutes. It was left running.` | The installer or uninstaller hung. Check the device. |
| `the source offers no build for ...` | The vendor has nothing for this device's architectures. |
| `The vendor served X (the version feed said Y)` | Chrome only: the MSI was newer or older than the feed; judged against the file. |
