# Deploying with PDQ Connect

PDQ Connect runs PowerShell steps as SYSTEM and passes the script's exit code through, so
Installomatic fits in a single PowerShell step. One package per app.

## Build the package

1. **Packages > New package**, e.g. "Firefox (native arch)".
2. Add one **PowerShell** step. Paste the whole of `dist/Installomatic.ps1`.
3. Near the top, set the label and options:
   ```powershell
   $DefaultLabel            = 'firefox'
   $DefaultReportOnly       = $true     # first run: report only
   $DefaultInstallIfMissing = $false    # $true for an "install" package (e.g. onboarding)
   $DefaultCloseRunning     = $false
   ```
4. **Success codes: `0` only.** Exit 2 (app open, skipped) then shows as failed, so skipped
   devices stay visible. If you'd rather count skips as success, add `2`.
5. Save.

PDQ appends its own lines to the script (it exits with `$LASTEXITCODE` and fails the step if
anything was written to the error stream). Installomatic writes only to the success stream, so its
own exit codes come through unchanged.

## Roll it out

1. Deploy with `$DefaultReportOnly = $true` to a few devices, including an ARM64 one. Read each
   device's output: it shows the device type, what's installed and the plan.
2. Set `$DefaultReportOnly = $false` and deploy to one test device. Check the output ends with
   `Installed: ...` and the right architecture.
3. Then the rest.

Editing the script of an existing PDQ package may keep the same package version, so targets still
queued from an earlier deployment run whatever the script says now.

## Keep apps updated: use a schedule, not "Automatic"

A custom package never gets a new version from PDQ's library, so an automation with the
**Automatic** trigger ("run when the package is updated") will never fire for it. Use a
**Recurring** trigger instead, e.g. **daily, overnight** (automations run on UTC). A device that's
already current exits in a second or two.

Good targets: PDQ's built-in dynamic groups for the app (e.g. "<App> (old)"), or "devices with
<App> installed". Recurring deployments queue for offline devices; a device that wakes after
several days may run it several times, which is harmless.

## Retire the library package's automation

If a PDQ library package for the same app is still on an automation, it may put the x64 build back
on ARM64 devices the next time PDQ publishes a version. Pause or delete that automation once the
Installomatic package is running.

## Onboarding

For a new-device package, set `$DefaultInstallIfMissing = $true`. One step per app, each its own
copy of the script with its own label, or one step per app inside a single package.
