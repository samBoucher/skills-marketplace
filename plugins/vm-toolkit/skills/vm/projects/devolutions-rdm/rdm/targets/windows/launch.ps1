# Starts the Debug build on R: in the signed-in desktop session. SSH runs in session 0 (no desktop),
# so an Interactive scheduled task launches it as rdmtest instead.
$exe = 'R:\RDM\Windows\RemoteDesktopManager\Program\bin\Debug\net10.0-windows10.0.19041\RemoteDesktopManager.exe'
if (-not (Test-Path $exe)) {
    throw "Not built yet: $exe"
}
Get-Process RemoteDesktopManager -ErrorAction SilentlyContinue | Stop-Process -Force
# The Dev only menu (UI control demos, developer console) shows only on a machine named *DEVOLUTIONS*, else with this
# override; the guest is a test machine, so turn it on. RDM reads it once at startup.
$key = 'HKLM:\SOFTWARE\RemoteDesktopManager'
if (-not (Test-Path $key)) { New-Item -Path $key | Out-Null }
Set-ItemProperty -Path $key -Name IsDevelopmentComputer -Value '1' -Type String
# An Interactive task runs only in rdmtest's signed-in session: with none (autologon stopped at the sign-in screen), it
# never starts, and its result (0x0) says nothing.
if (-not (query user 2>&1 | Select-String -Quiet rdmtest)) {
    throw 'no desktop session for rdmtest: autologon failed, see the screen (a screenshot shows where it stopped)'
}
$action = New-ScheduledTaskAction -Execute $exe -Argument '/NoSplashScreen' -WorkingDirectory (Split-Path $exe)
$principal = New-ScheduledTaskPrincipal -UserId rdmtest -LogonType Interactive
Register-ScheduledTask -TaskName VmRun -Action $action -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName VmRun
Start-Sleep 3
# 0x41301 = running (good); 0x80070005 = access denied (usually the share's execute permission)
$result = (Get-ScheduledTaskInfo VmRun).LastTaskResult
'task result: 0x{0:X}' -f $result
if ($result -eq 0x41301) { 'LAUNCH OK' }
