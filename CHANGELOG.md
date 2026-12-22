# Changelog

## 0.1.0 (unreleased)

- First version: engine (WMI CPU detection, PE-based install detection, signature or SHA256
  verification, safe architecture swaps, exit codes 0/1/2), single-file build, test suite.
- Sources: `vendor` and `github`. No catalogue dependencies.
- Installers are waited on by themselves, with a 45-minute limit, so one that starts the app no
  longer blocks the run. A failed install always exits 1.
- `Detect.VersionField = 'DisplayVersion'`, used by `citrixworkspace`.
- `Block`: a label can refuse a change its vendor doesn't support. `citrixworkspace` uses it for
  architecture changes and for updating the ARM64 preview.
- Labels: `firefox`, `googlechrome`, `zoom`, `ringcentral`, `citrixworkspace`, `adobeacrobat`
  (32-bit on ARM64, per Adobe), `7zip`.
