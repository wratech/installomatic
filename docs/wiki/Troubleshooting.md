# Troubleshooting

Start with `-ReportOnly` on the affected device; its first two lines usually explain the problem.

## Exit 2 every day

The app is open whenever the job runs. Options:
- Run the job when the device is on but the app is usually closed (overnight, or at startup).
- Use `-CloseRunning` (`$DefaultCloseRunning = $true`). Browsers offer to restore their tabs.
- For apps with a reliable own updater (Chrome, Zoom), let the app update itself and run
  Installomatic less often, mainly to fix architecture.

## "Installed: ... but its exe is missing or unreadable"

The uninstall entry exists but the exe isn't where the label looks. Either the install is broken
(Installomatic plans a **repair**) or the app installed somewhere the label doesn't know. Find the
exe and add its path to the label's `Detect.Exe` list.

## "not installed" but the app is there

- Per-user install (in the user's AppData, registered under HKCU): not supported.
- The `DisplayName` regex doesn't match this edition's name. Check the name in
  *Settings > Apps* or the registry and adjust the label.

## Signature not trusted

`Installer signature not trusted: <Status> / '<subject>'`:
- `NotSigned` / `HashMismatch`: the download is broken or not what the vendor publishes. Don't
  bypass it; retry, and report it if it persists.
- `Valid` but a different subject: the vendor changed its signing certificate's organisation
  name. Update the label's `Publisher` regex after checking the new certificate is genuinely the
  vendor's.

## It keeps planning an update after installing

The version on disk is lower than the version the vendor's feed reports. Usually the label is
comparing the wrong field (e.g. a ProductVersion like `7.2.5 (51704)`). Set
`Detect.VersionField` to `FileVersion` or `FileParts`.

## A swap left the device without the app

Output contains `THIS DEVICE MAY HAVE NO <APP> NOW`. The marker
`C:\ProgramData\Installomatic\<label>.swap-pending` makes the next run reinstall it even without
`-InstallIfMissing`. If your deployment targets only devices that have the app, deploy to this
device by hand once.

## PowerShell says running scripts is disabled

Call it with `powershell.exe -ExecutionPolicy Bypass -File ...`. Deployment tools usually do this
already.

## Downloads are slow

Windows PowerShell 5.1 is slow at downloads when the progress bar is on; Installomatic turns it
off. Some installers are large (Citrix and Adobe are 0.5 to 0.9 GB).

## GitHub rate limit (7-Zip)

GitHub's API allows 60 unauthenticated requests an hour per public IP address. A large fleet
behind one address running a GitHub-based label at the same moment can hit it; stagger the runs.

## Acrobat crashes on ARM64

See Adobe's help article "Applications crash on ARM64-based Windows devices" (wrong Visual C++
runtime files; Adobe provides a repair tool).
