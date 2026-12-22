# Writing a Label

A label is a file `labels/<name>.ps1` that returns **one hashtable**. It's data: the only code
allowed is the `Latest` scriptblock of a `vendor` source, and that should be small. The file name
(lower case) is the label name.

## Template

```powershell
# What app, where it comes from, anything unusual about it.
@{
  Name          = 'Example App'
  Processes     = @('example')                 # process names without .exe; checked before installing
  Architectures = @('arm64', 'x64', 'x86')      # builds this label may install
  # DeviceArchitectures = @{ arm64 = @('x86') } # optional: exact builds for one kind of device

  Detect        = @{
    DisplayName  = '^Example App'              # regex on the uninstall entry's DisplayName
    Exclude      = 'Plugin|Add-in'             # optional regex: entries to ignore
    Exe          = @('{InstallDir}\example.exe', '{ProgramFiles}\Example\example.exe')
    VersionField = 'ProductVersion'            # ProductVersion | FileVersion | FileParts | DisplayVersion
  }

  Installer     = @{ Type = 'msi'; Args = '' } # msi | nsis | inno | exe (exe needs Args)
  # Uninstall   = @{ Command = '{InstallDir}\uninstall.exe'; Args = '/S' }   # only if needed

  Publisher     = 'O=Example Corp'             # regex on the signer's certificate subject
  # Verify      = 'sha256'                     # instead of Publisher, only for unsigned installers

  Source        = @{ Type = 'vendor'; Latest = { param($Arch, $Installed) ... } }
}
```

## Fields

| Field | Required | Notes |
|---|---|---|
| `Name` | yes | Shown in output. |
| `Processes` | no | If any is running, the device is skipped (exit 2) unless `-CloseRunning`. |
| `Architectures` | no | Default: whatever the device can run. |
| `DeviceArchitectures` | no | Replaces the preference order for one device type. |
| `Detect.DisplayName` | yes | Regex. First matching entry wins (non-system entries first). |
| `Detect.Exclude` | no | Regex of entries to skip. |
| `Detect.Exe` | yes | Candidate paths, first that exists wins. Tokens: `{InstallDir}` (from the entry: `InstallLocation`, else `DisplayIcon`'s folder, else the uninstaller's folder), `{ProgramFiles}` (always the 64-bit one), `{ProgramFilesX86}`. Wildcards allowed (newest match wins), e.g. a version in a folder name. |
| `Detect.VersionField` | no | `ProductVersion` (default), `FileVersion`, `FileParts` (the four numbers of the binary version), or `DisplayVersion` (the uninstall entry's version, for suites whose exes have their own version numbers). |
| `Installer.Type` | yes | `msi` (`/qn /norestart`), `nsis` (`/S`), `inno` (`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-`), `exe` (only `Args`). |
| `Installer.Args` | no | Extra switches (MSI properties, etc.). Required for `exe`. |
| `Block` | no | Scriptblock given the planned action, the installed app and the target architecture. Return a reason to refuse that change (e.g. Citrix can't move to ARM64 without a restart). The run then changes nothing and exits 1. |
| `Installer.TrustServedVersion` | no | MSI only: judge against the downloaded MSI's ProductVersion (for unversioned download URLs). |
| `Uninstall` | no | Used for swaps when the entry isn't an MSI. `Command` + `Args`, or `UseUninstallString = $true` + extra `Args`. Otherwise `QuietUninstallString` is used. |
| `Publisher` | one of | Regex on the signing certificate's subject. Strongly preferred. |
| `Verify = 'sha256'` | one of | Only for vendors that don't sign. Needs a source that returns `Sha256`. |
| `Source` | yes | See [Sources](Sources). |

## Rules of thumb

- **Straight from the vendor.** Version and download both come from the vendor (its API, update
  feed, CDN or its own GitHub releases). No third-party catalogues.
- **Versioned URLs** where the vendor has them, so the version you compare is the file you get.
- **Find the right regexes on a real device.** In PowerShell:
  ```powershell
  Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                   'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' |
    Where-Object DisplayName -match 'Example' |
    Select-Object DisplayName, DisplayVersion, InstallLocation, DisplayIcon, UninstallString
  ```
- **Find the publisher** from a downloaded installer:
  `(Get-AuthenticodeSignature .\setup.exe).SignerCertificate.Subject`.
- **Check what the vendor supports on ARM.** Some vendors support only an emulated build there
  (Adobe: x86 only). Use `DeviceArchitectures` for that.
- **ASCII only.** The build refuses any non-ASCII character.

## Test it

```powershell
powershell.exe -NoProfile -File .\build.ps1
powershell.exe -NoProfile -File .\dist\Installomatic.ps1 -Label example -ReportOnly
powershell.exe -NoProfile -File .\tests\Test-Installomatic.ps1 -SkipDownloads
```

The test suite runs every label automatically: real state, simulated devices and versions, and a
check that each download URL exists. See [Building and Testing](Building-and-Testing).
