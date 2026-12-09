# Starts the build verify made, from R:, in the signed-in desktop session. SSH runs in session 0 (no desktop), so an
# Interactive scheduled task launches it as rdmtest instead.
$exe = Get-ChildItem 'R:\TODO\bin\Debug' -Recurse -Filter 'TODO.exe' -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
if (-not $exe) {
    throw 'Not built yet: no TODO.exe under R:\TODO\bin\Debug'
}
Get-Process 'TODO-process-name' -ErrorAction SilentlyContinue | Stop-Process -Force
# An Interactive task runs only in rdmtest's signed-in session: with none (autologon stopped at the sign-in screen), it
# never starts, and its result (0x0) says nothing.
if (-not (query user 2>&1 | Select-String -Quiet rdmtest)) {
    throw 'no desktop session for rdmtest: autologon failed, see the screen (a screenshot shows where it stopped)'
}
$action = New-ScheduledTaskAction -Execute $exe -WorkingDirectory (Split-Path $exe)
$principal = New-ScheduledTaskPrincipal -UserId rdmtest -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName VmRun -Action $action -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName VmRun
Start-Sleep 3
# 0x41301 = running (good); 0x80070005 = access denied (usually the share's execute permission)
$result = (Get-ScheduledTaskInfo VmRun).LastTaskResult
'task result: 0x{0:X}' -f $result
if ($result -eq 0x41301) { 'LAUNCH OK' }
