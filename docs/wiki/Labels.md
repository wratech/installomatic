# Labels

Each label is one app. List the ones in your build with `-ListLabels`.

| Label | App | Builds | Version comes from | Download checked by | Status |
|---|---|---|---|---|---|
| `firefox` | Mozilla Firefox (release) | arm64, x64, x86 | Mozilla product-details | Signature: Mozilla Corporation | Report-only tested. The script it was ported from has done real installs and an x64-to-ARM64 swap |
| `googlechrome` | Google Chrome (Stable, enterprise MSI) | arm64, x64, x86 | Google VersionHistory API | Signature: Google LLC | Report-only tested |
| `zoom` | Zoom Workplace (MSI) | arm64, x64, x86 | Zoom download API | Signature: Zoom Communications | Report-only tested |
| `ringcentral` | RingCentral desktop (MSI) | arm64, x64 | RingCentral update feed | Signature: RingCentral, Inc. | Report-only tested |
| `citrixworkspace` | Citrix Workspace app | arm64, x64, x86 | Citrix auto-update catalog | Signature: Citrix Systems | Fresh ARM64 install and detection proven, but with 2603, not 2610; updates and x64/x86 installs not run yet |
| `adobeacrobat` | Adobe Acrobat / Reader (unified) | x64; **x86 on ARM64** | Adobe Reader products API | Signature: Adobe Inc. | Report-only tested |
| `7zip` | 7-Zip | arm64, x64, x86 | 7-Zip GitHub releases | **SHA256 only** (unsigned) | Report-only tested |

"Report-only tested" means: detection, version lookup, planning, the download URL for every build,
and (for most) downloading and verifying the installer have been tested; an actual install by
Installomatic hasn't run yet.

## Per-label notes

### firefox
- Release channel only; ESR and per-user installs are left alone.
- Keeps the installed language (from the uninstall entry, e.g. `Mozilla Firefox (x64 de)`); new
  installs get en-US.
- Uninstall for a swap uses Mozilla's `uninstall\helper.exe /S`. Profiles live in the user's
  AppData and aren't touched. A taskbar pin may need re-pinning.
- If you disable Firefox's own updater by policy (`DisableAppUpdate`), Installomatic is the only
  update path; schedule it daily.

### googlechrome
- Version = the newest Stable release rolled out to at least half of users (Google stages
  rollouts). Google's MSI download URL has no version in it, so Installomatic also reads the
  downloaded MSI's ProductVersion and judges the install against what Google actually served.
- Chrome also updates itself; Installomatic mainly fixes the architecture and installs it.

### zoom
- Zoom publishes separate versions for x64, ARM64 and 32-bit; the 32-bit line can be a release
  behind.
- Installs with `ZoomAutoUpdate=1`.
- Zoom's version text looks like `7.2.5 (51704)`, so the label compares the exe's numeric file
  version.

### ringcentral
- x64 and ARM64 only.
- The ARM64 MSI registers under `WOW6432Node` and installs into `Program Files (x86)`, yet the
  exe is native ARM64. Installomatic judges by the exe, so it reports this correctly.

### citrixworkspace
- Follows Citrix's own auto-update **Current** stream, which trails the newest release on Citrix's
  website by design. A newer installed build counts as up to date.
- ARM64 and x64 use Citrix's versioned full installers; x86 uses the catalog's installer and its
  SHA256 as well as the signature.
- **ARM64 gets 2607 or later.** Citrix supports native ARM64 in production from 2607; its 2603 ARM64
  build is an evaluation-only preview
  ([Citrix's ARM64 FAQ](https://docs.citrix.com/us/en/citrix-workspace-app-for-windows/2610/citrix-workspace-app-arm64-faq.html)).
  Until the Current stream gets there, ARM64 devices get 2610 (26.10.0.31).
- **It won't move a device to ARM64 from another build, or update the ARM64 preview.** Citrix
  requires an uninstall, a restart and then a clean install, and Installomatic doesn't restart
  devices. It says so, changes nothing and exits 1. By hand: uninstall Citrix, restart, then run with
  `-InstallIfMissing`.
- **It won't move 32-bit to 64-bit on x64 devices either.** Citrix does that in place
  ([Citrix's 64-bit FAQ](https://docs.citrix.com/us/en/citrix-workspace-app-for-windows/2610/transition-to-64-bit-faq.html));
  Installomatic's swap would uninstall first.
- As of 2610, Citrix lists the native ARM64 plugins for Teams, Zoom and Webex optimization as "TBD".
  Check that before moving people who rely on them off the emulated build.
- Only an open session counts as "app open". Citrix's background processes run all the time.
- Installs with `/silent /noreboot /AutoUpdateCheck=auto /EnableCEIP=false`.
- The version comes from the uninstall entry, because Citrix's exes carry their own component versions
  (`wfica32.exe` is 26.3.20.5 in package 26.3.20.31). The architecture still comes from the exe.

### adobeacrobat
- **ARM64 devices get the 32-bit build.** Adobe supports only the 32-bit (x86) Acrobat and Reader
  on Windows ARM, in emulation (Adobe help: "ARM processor support | Adobe Acrobat and Acrobat
  Reader on Windows"). Adobe ships no native ARM64 build for enterprise deployment, and its 64-bit
  installer is an x64-only package. An x64 install on an ARM64 device is swapped back to 32-bit.
- x64 devices get the 64-bit build; a 32-bit install there is swapped to 64-bit.
- English (US) installer. Updates run the full installer over the old version.
- Adobe documents crashes on ARM64 caused by wrong Visual C++ runtimes and offers a repair tool
  (help article "Applications crash on ARM64-based Windows devices").

### 7zip
- 7-Zip's installers are **not signed**, so the label checks the SHA256 that GitHub lists for the
  release file. That catches a corrupted download, not a tampered release.
- Only the .exe installers have an ARM64 build.

## Not covered (and why)

| App | Reason |
|---|---|
| Microsoft 365 Apps | Use the Office Deployment Tool; it already picks the right architecture. |
| Store apps (e.g. HEVC Video Extensions) | Installed from the Microsoft Store, not an installer. |
| Apps tied to your own server (e.g. emergency-alert clients) | The installer is organisation-specific. |

Want another app? See [Writing a Label](Writing-a-Label).
