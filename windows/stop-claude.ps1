# GoldCage One-Click Safe Stop (Windows) — "Claude遣返洛杉矶"
# Part of GoldCage Windows Pro Pack (upstream: https://github.com/jidouqie/goldcage)
# Closes the standalone Claude window, exits the system tray helper, and gracefully stops GoldCage containers (preserving all login state).

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$IcoPath = Join-Path $PSScriptRoot 'claude-stop.ico'
$EnvFile = Join-Path $Root '.env'
$LogFile = Join-Path $env:LOCALAPPDATA 'GoldCageLauncher\launcher.log'
$StopFlag = Join-Path $env:LOCALAPPDATA 'GoldCageLauncher\tray.stop'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $LogFile) | Out-Null

function Write-Log([string]$msg) {
    try {
        $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        Add-Content -LiteralPath $LogFile -Value "[$ts] [STOP] $msg" -Encoding UTF8
    } catch { }
}

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\GoldCageClaudeStopper', [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class ClaudeStopWin {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr h);
    [DllImport("user32.dll")] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    public const uint WM_CLOSE = 0x0010;

    public static IntPtr[] ListWindows(uint[] pids) {
        var r = new List<IntPtr>();
        EnumWindows((h, l) => {
            if (!IsWindowVisible(h) || GetWindowTextLength(h) == 0) return true;
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            if (Array.IndexOf(pids, pid) >= 0) r.Add(h);
            return true;
        }, IntPtr.Zero);
        return r.ToArray();
    }

    public static string GetTitle(IntPtr h) {
        var sb = new StringBuilder(256);
        GetWindowText(h, sb, 256);
        return sb.ToString();
    }
}
"@

$machinePath = [System.Environment]::GetEnvironmentVariable('Path', 'Machine')
$userPath = [System.Environment]::GetEnvironmentVariable('Path', 'User')
$dockerBin = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\resources\bin'
$env:Path = "$dockerBin;$machinePath;$userPath"

function Get-EnvValue([string]$Key, [string]$Default = '') {
    if (-not (Test-Path -LiteralPath $EnvFile)) { return $Default }
    $line = Get-Content -LiteralPath $EnvFile -Encoding UTF8 | Where-Object { $_ -match "^$Key=" } | Select-Object -Last 1
    if ($null -eq $line) { return $Default }
    $val = $line.Substring($Key.Length + 1).Trim()
    if ($val -eq '') { return $Default }
    return $val
}

$DesktopPort = Get-EnvValue 'DESKTOP_PORT' '3000'
$UiTitle = Get-EnvValue 'UI_TITLE' 'Desktop'

function Close-ClaudeAppWindows {
    $pids = [uint32[]]@(Get-Process chrome, msedge -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($pids.Count -eq 0) { return }
    foreach ($h in [ClaudeStopWin]::ListWindows($pids)) {
        $t = [ClaudeStopWin]::GetTitle($h)
        if ($t -eq $UiTitle -or $t -like "*$UiTitle*127.0.0.1*" -or $t -like "127.0.0.1:$DesktopPort*") {
            [void][ClaudeStopWin]::PostMessage($h, [ClaudeStopWin]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero)
        }
    }
}

function Run-SilentProcess([string]$FilePath, [string]$Arguments, [string]$WorkDir = $Root, [int]$TimeoutSec = 60, [scriptblock]$OnTick = $null) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = $Arguments
    $psi.WorkingDirectory = $WorkDir
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $p.HasExited) {
        if ($OnTick) { & $OnTick }
        if ($sw.Elapsed.TotalSeconds -gt $TimeoutSec) {
            try { $p.Kill() } catch { }
            return -1
        }
        Start-Sleep -Milliseconds 100
    }
    return $p.ExitCode
}

$splash = $null
$lblTitle = $null
$lblStatus = $null
$lblSub = $null
$pb = $null

function Show-Status([string]$TitleText, [string]$StatusText, [string]$SubText, [System.Drawing.Color]$TitleColor, [bool]$ShowBar = $true) {
    if ($null -eq $script:splash) {
        $f = New-Object System.Windows.Forms.Form
        $f.Text = 'Claude遣返洛杉矶'
        $f.Size = New-Object System.Drawing.Size(420, 140)
        $f.StartPosition = 'CenterScreen'
        $f.FormBorderStyle = 'None'
        $f.TopMost = $true
        $f.BackColor = [System.Drawing.Color]::FromArgb(28, 28, 30)
        $f.Padding = New-Object System.Windows.Forms.Padding(1)
        if (Test-Path -LiteralPath $IcoPath) {
            try { $f.Icon = New-Object System.Drawing.Icon($IcoPath) } catch { }
        }

        $panel = New-Object System.Windows.Forms.Panel
        $panel.Dock = 'Fill'
        $panel.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 34)
        $f.Controls.Add($panel)

        if (Test-Path -LiteralPath $IcoPath) {
            try {
                $pic = New-Object System.Windows.Forms.PictureBox
                $pic.Location = New-Object System.Drawing.Point(24, 26)
                $pic.Size = New-Object System.Drawing.Size(48, 48)
                $pic.SizeMode = 'Zoom'
                $iconObj = New-Object System.Drawing.Icon($IcoPath, 48, 48)
                $pic.Image = $iconObj.ToBitmap()
                $panel.Controls.Add($pic)
            } catch { }
        }

        $t = New-Object System.Windows.Forms.Label
        $t.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 11.5, [System.Drawing.FontStyle]::Bold)
        $t.Location = New-Object System.Drawing.Point(86, 20)
        $t.Size = New-Object System.Drawing.Size(310, 26)
        $panel.Controls.Add($t)

        $st = New-Object System.Windows.Forms.Label
        $st.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
        $st.ForeColor = [System.Drawing.Color]::FromArgb(240, 240, 242)
        $st.Location = New-Object System.Drawing.Point(86, 52)
        $st.Size = New-Object System.Drawing.Size(310, 22)
        $panel.Controls.Add($st)

        $sub = New-Object System.Windows.Forms.Label
        $sub.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
        $sub.ForeColor = [System.Drawing.Color]::FromArgb(160, 160, 170)
        $sub.Location = New-Object System.Drawing.Point(86, 78)
        $sub.Size = New-Object System.Drawing.Size(310, 22)
        $panel.Controls.Add($sub)

        $bar = New-Object System.Windows.Forms.ProgressBar
        $bar.Style = 'Marquee'
        $bar.MarqueeAnimationSpeed = 25
        $bar.Location = New-Object System.Drawing.Point(24, 110)
        $bar.Size = New-Object System.Drawing.Size(370, 10)
        $panel.Controls.Add($bar)

        $script:splash = $f
        $script:lblTitle = $t
        $script:lblStatus = $st
        $script:lblSub = $sub
        $script:pb = $bar
        $f.Show()
    }
    $script:lblTitle.Text = $TitleText
    $script:lblTitle.ForeColor = $TitleColor
    $script:lblStatus.Text = $StatusText
    $script:lblSub.Text = $SubText
    $script:pb.Visible = $ShowBar
    [System.Windows.Forms.Application]::DoEvents()
}

function Sleep-Pump([int]$TotalMs) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TotalMs) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 50
    }
}

$pump = { [System.Windows.Forms.Application]::DoEvents() }
$colorOrange = [System.Drawing.Color]::FromArgb(217, 119, 87)
$colorGreen  = [System.Drawing.Color]::FromArgb(74, 222, 128)
$colorRed    = [System.Drawing.Color]::FromArgb(248, 113, 113)

try {
    Write-Log '=== Stop requested ==='
    try { Set-Content -LiteralPath $StopFlag -Value 'stop' -Encoding ASCII } catch { }
    Show-Status '正在遣返洛杉矶' '1/2 正在合上 Claude 独立窗口...' '不会影响你平时的 Chrome 浏览器页面' $colorOrange $true
    Close-ClaudeAppWindows
    Sleep-Pump 300

    $dockerReady = ((Run-SilentProcess 'docker' 'info' $Root 10 $pump) -eq 0)
    if (-not $dockerReady) {
        Write-Log 'Docker engine is not running; already stopped.'
        Show-Status 'Claude 早已在洛杉矶老家' '✓ 后台隔离舱本来就没在运行' '现在可以放心关机或关梯子了' $colorGreen $false
        Sleep-Pump 1600
        exit 0
    }

    Show-Status '正在遣返洛杉矶' '2/2 正在将隔离舱安全停机送回加州...' '登录状态与记忆已打包随行，绝不丢失' $colorOrange $true
    $rc = Run-SilentProcess 'docker' 'compose stop' $Root 45 $pump
    if ($rc -eq 0) {
        Write-Log 'docker compose stop succeeded.'
        Show-Status 'Claude 已成功遣返洛杉矶' '✓ 隔离桌面与代理网关已全部停止' '登录状态已保留，下次点 Claude Code 接它回来' $colorGreen $false
        Sleep-Pump 1800
    } else {
        Write-Log "docker compose stop failed with code $rc"
        Show-Status '遣返遇到顽抗' "docker compose stop 返回错误码 $rc" '请检查 Docker Desktop 状态' $colorRed $false
        Sleep-Pump 2800
    }
} finally {
    if ($null -ne $script:splash) {
        try {
            $script:splash.Close()
            $script:splash.Dispose()
        } catch { }
    }
    try { $mutex.ReleaseMutex() } catch { }
    try { $mutex.Dispose() } catch { }
}
