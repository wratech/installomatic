# Scheduled Task

Without a deployment tool, a Windows scheduled task can keep apps current.

```powershell
# Run as administrator. Copies the script and runs it daily at 03:00 as SYSTEM for each label.
$dir = "$env:ProgramData\Installomatic"
New-Item -ItemType Directory -Path $dir -Force | Out-Null
Copy-Item .\Installomatic.ps1 "$dir\Installomatic.ps1" -Force

foreach ($label in 'firefox', 'googlechrome', 'zoom') {
  $action  = New-ScheduledTaskAction -Execute 'powershell.exe' `
             -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$dir\Installomatic.ps1`" -Label $label"
  $trigger = New-ScheduledTaskTrigger -Daily -At 3am
  Register-ScheduledTask -TaskName "Installomatic - $label" -Action $action -Trigger $trigger `
    -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
}
```

To keep a log, add `*>> "$dir\$label.log"` style redirection inside a small wrapper `.cmd`, or read
the task's history in Task Scheduler.

Remove with `Unregister-ScheduledTask -TaskName 'Installomatic - firefox' -Confirm:$false`.
