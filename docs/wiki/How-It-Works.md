# How It Works

Every run goes through the same steps.

## 1. What is this device?

The CPU comes from WMI, `Win32_Processor.Architecture`: **12** ARM64, **9** x64, **0** x86. A 32-bit
OS counts as x86.

WMI is used because the PowerShell running the script may itself be emulated. On an ARM64 device,
an x64 or x86 PowerShell reports `PROCESSOR_ARCHITECTURE=AMD64` or `x86`, but WMI still says ARM64.

## 2. Which builds are acceptable, best first?

| Device | Order |
|---|---|
| ARM64 | arm64, x64, x86 |
| x64 | x64, x86 |
| x86 | x86 |

A label can narrow this (`Architectures`) or replace it for one kind of device
(`DeviceArchitectures`, e.g. Acrobat on ARM64 is x86 only).

## 3. What is installed?

Installomatic finds the app's uninstall entry by its `DisplayName` (in both the 64-bit and 32-bit
registry views), then judges the **exe on disk**:

- **Architecture** from the exe's PE header: `0xAA64` ARM64, `0x8664` x64, `0x014C` x86.
- **Version** from the exe's version info.

The registry location and install folder are not used to judge architecture, because they're
unreliable: RingCentral's native ARM64 MSI registers under `WOW6432Node` and installs into
`Program Files (x86)`.

## 4. What's the latest?

The label's source is asked for each acceptable build in order; the first one the vendor offers is
the **target**. So an app with no ARM64 build gets x64 on ARM64, and isn't swapped back and forth.

## 5. Plan

| Situation | Plan |
|---|---|
| Not installed | nothing (exit 0), or **install** with `-InstallIfMissing` |
| Not installed, but a swap marker exists | **reinstall** (an earlier swap didn't finish) |
| Entry exists but the exe is missing | **repair** |
| Installed build is better than the vendor offers (e.g. native ARM64, vendor now offers x64 only) | keep it (exit 0) |
| Wrong architecture | **swap** (uninstall, then install) |
| Right architecture, older | **update** |
| Right architecture, current | nothing (exit 0) |

`-ReportOnly` stops here.

## 6. Is the app open?

If any of the label's processes are running, the device is skipped with **exit 2**, rather than
replacing files under a running app. `-CloseRunning` closes them instead.

A label can refuse a change its vendor doesn't support, such as switching Citrix's architecture without
a restart. The run then says why, changes nothing and exits 1.

## 7. Download and verify

The installer is downloaded to a new temp folder and checked before it runs:

- **Signature**: Authenticode status must be `Valid`, and the signer must match the label's
  publisher (e.g. `O=Mozilla Corporation`), or
- **SHA256** (only for vendors that don't sign): the file's hash must match the vendor's published
  hash.

A label must have one or the other; there is no way to run an unchecked installer.

## 8. Swap: uninstall first

For a wrong-architecture install, Installomatic writes a marker,
`C:\ProgramData\Installomatic\<label>.swap-pending`, then uninstalls. The uninstall command is, in
order: the entry's MSI product code (`msiexec /x`), the label's own uninstall command, or the
entry's `QuietUninstallString`. It waits up to 5 minutes for the old exe to disappear.

## 9. Install, then check what's on disk

The installer runs silently (MSI `/qn /norestart`, NSIS `/S`, Inno `/VERYSILENT ...`, or the
label's switches). Then the run passes only if the exe on disk is the **target architecture** and
**at least the latest version**. Installer exit codes are reported but don't decide the result.

It waits up to 45 minutes for the installer itself, not for anything the installer leaves running,
then up to 5 minutes for the app to appear. An installer still going after 45 minutes is an error; it
is left running and its temp files are kept.

On success the swap marker is removed. If the install failed after an uninstall, the output says
so in capitals: the device may now have no copy of the app. The next run reinstalls it even
without `-InstallIfMissing`.

## What it never does

- Change user data or profiles.
- Uninstall an app except to swap its architecture.
- Touch per-user installs (HKCU).
- Use winget, Evergreen, Chocolatey or any other catalogue. Each label talks to its vendor.
