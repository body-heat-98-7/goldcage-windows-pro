# Creates Desktop shortcuts for GoldCage One-Click Launcher & Safe Stopper
# Run from inside your GoldCage `windows/` folder.

$ErrorActionPreference = 'Stop'
$WinDir = $PSScriptRoot
$Desktop = [Environment]::GetFolderPath('Desktop')
$Wsh = New-Object -ComObject WScript.Shell

$launchLnk = Join-Path $Desktop 'Claude Code.lnk'
$s1 = $Wsh.CreateShortcut($launchLnk)
$s1.TargetPath = 'wscript.exe'
$s1.Arguments = "`"$(Join-Path $WinDir 'launch-claude.vbs')`""
$s1.WorkingDirectory = Split-Path -Parent $WinDir
$s1.Description = '一键启动 GoldCage 洛杉矶隔离舱并打开 Claude Code'
$ico1 = Join-Path $WinDir 'claude.ico'
if (Test-Path -LiteralPath $ico1) { $s1.IconLocation = "$ico1,0" }
$s1.Save()

$stopLnk = Join-Path $Desktop 'Claude遣返洛杉矶.lnk'
$s2 = $Wsh.CreateShortcut($stopLnk)
$s2.TargetPath = 'wscript.exe'
$s2.Arguments = "`"$(Join-Path $WinDir 'stop-claude.vbs')`""
$s2.WorkingDirectory = Split-Path -Parent $WinDir
$s2.Description = '一键安全停机 GoldCage 隔离舱（保留登录态）'
$ico2 = Join-Path $WinDir 'claude-stop.ico'
if (Test-Path -LiteralPath $ico2) { $s2.IconLocation = "$ico2,0" }
$s2.Save()

Write-Host "已生成桌面快捷方式：" -ForegroundColor Green
Write-Host "  - $launchLnk"
Write-Host "  - $stopLnk"
