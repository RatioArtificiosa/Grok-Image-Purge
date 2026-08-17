# Install logon + 3-minute watchdog so the tray survives reboot and crash.
$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Ensure = Join-Path $ScriptDir 'ensure-grok-image-purge-tray.vbs'
$Wscript = "$env:WINDIR\System32\wscript.exe"
$TaskName = 'GrokImagePurgeWatchdog'
$StartupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Grok Image Purge.lnk'

if (-not (Test-Path -LiteralPath $Ensure)) { throw "Missing $Ensure" }

$w = New-Object -ComObject WScript.Shell
$sc = $w.CreateShortcut($StartupLnk)
$sc.TargetPath = $Wscript
$sc.Arguments = "//nologo `"$Ensure`""
$sc.WorkingDirectory = $ScriptDir
$sc.WindowStyle = 7
$sc.Description = 'Start Grok Image Purge tray if it is not running'
$sc.Save()
Write-Host "startup_shortcut  $StartupLnk"

$tr = "`"$Wscript`" //nologo `"$Ensure`""
schtasks.exe /Create /TN 'GrokImagePurgeLogon' /SC ONLOGON /RL LIMITED /F /TR $tr | Out-Host
schtasks.exe /Create /TN 'GrokImagePurgeWatchdog' /SC MINUTE /MO 3 /RL LIMITED /F /TR $tr | Out-Host
Write-Host 'scheduled_tasks   GrokImagePurgeLogon (at sign-in)'
Write-Host 'scheduled_tasks   GrokImagePurgeWatchdog (every 3 minutes)'

& $Wscript //nologo $Ensure
Write-Host 'ensure_ran        started widget if it was down'
