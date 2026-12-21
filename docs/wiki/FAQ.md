# FAQ

**Is this related to Installomator?**
It borrows the idea (one script, apps by label, straight from the vendor) from
[Installomator](https://github.com/Installomator/Installomator) for macOS. It's a separate project
for Windows, not affiliated with it.

**Why not winget?**
winget picks the right architecture, but its community manifests can lag vendor releases by hours
to weeks, and it needs App Installer set up for SYSTEM. Installomatic asks the vendor directly.

**Why not Evergreen or another catalogue?**
To have no dependency in between: each label talks to its vendor, and the script needs nothing but
Windows PowerShell 5.1 and HTTPS.

**Does it work on x64 and x86 devices too?**
Yes. It picks the best build for whatever device it runs on, and swaps a 32-bit install for a
64-bit one on x64 where the label allows.

**Will it replace a native ARM64 app with x64?**
No. If the installed build is a better fit than anything the vendor offers, it's kept.

**Why does Acrobat get 32-bit on ARM64?**
Adobe supports only the 32-bit build on Windows ARM. See [Labels](Labels).

**Does it uninstall apps?**
Only to swap a wrong-architecture install, and then it installs the right build straight after.

**What about user data?**
Installomatic never deletes user data. Profiles and settings live in the users' folders, and a swap
uninstalls with the vendor's normal silent uninstall, without any "remove user data" option.

**Does it need internet access to anything besides the vendor?**
Only `api.github.com`/`github.com` for GitHub-based labels (7-Zip).

**Can I run it without admin rights?**
`-ReportOnly` yes; installs need SYSTEM or an administrator.

**What does it change on the device besides the app?**
A swap writes `C:\ProgramData\Installomatic\<label>.swap-pending` while it works, removed on
success. Installers are downloaded to a temp folder that's deleted afterwards.
