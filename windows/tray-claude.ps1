# GoldCage Claude System Tray Helper (Windows)
# Part of GoldCage Windows Pro Pack (upstream: https://github.com/jidouqie/goldcage)
# - Lives silently in the Windows bottom-right notification area while GoldCage is running
# - Lets you click top-right X on the Claude window so it leaves the taskbar while Docker/Claude keeps running tasks in the background
# - Click tray icon to instantly restore/reopen the Claude window; right-click to stop ("Claude遣返洛杉矶")
# - Holds persistent 48x48 / 24x24 HICON handles so Chrome cannot overwrite the crisp taskbar & titlebar icon

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$IcoPath = Join-Path $PSScriptRoot 'claude.ico'
$PngPath = Join-Path $PSScriptRoot 'claude.png'
$LaunchVbs = Join-Path $PSScriptRoot 'launch-claude.vbs'
$StopVbs = Join-Path $PSScriptRoot 'stop-claude.vbs'
$EnvFile = Join-Path $Root '.env'
$StateDir = Join-Path $env:LOCALAPPDATA 'GoldCageLauncher'
$StopFlag = Join-Path $StateDir 'tray.stop'
New-Item -ItemType Directory -Force -Path $StateDir | Out-Null

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\GoldCageClaudeTray', [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

if (Test-Path -LiteralPath $StopFlag) {
    Remove-Item -LiteralPath $StopFlag -Force -ErrorAction SilentlyContinue
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class ClaudeTrayWin {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr h);
    [DllImport("user32.dll")] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern IntPtr LoadImage(IntPtr hInst, string lpszName, uint uType, int cxDesired, int cyDesired, uint fuLoad);
    [DllImport("user32.dll")]
    public static extern bool DestroyIcon(IntPtr hIcon);

    public const uint WM_CLOSE = 0x0010;
    public const uint WM_GETICON = 0x007F;
    public const uint WM_SETICON = 0x0080;
    public const uint IMAGE_ICON = 1;
    public const uint LR_LOADFROMFILE = 0x0010;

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

function Get-EnvValue([string]$Key, [string]$Default = '') {
    if (-not (Test-Path -LiteralPath $EnvFile)) { return $Default }
    $line = Get-Content -LiteralPath $EnvFile -Encoding UTF8 | Where-Object { $_ -match "^$Key=" } | Select-Object -Last 1
    if ($null -eq $line) { return $Default }
    $val = $line.Substring($Key.Length + 1).Trim()
    if ($val -eq '') { return $Default }
    return $val
}

$DesktopPort = [int](Get-EnvValue 'DESKTOP_PORT' '3000')
$UiTitle = Get-EnvValue 'UI_TITLE' 'Desktop'

function Test-TcpPort([string]$HostName, [int]$Port, [int]$TimeoutMs = 350) {
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $ar = $client.BeginConnect($HostName, $Port, $null, $null)
        $ok = $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($ok -and $client.Connected) {
            $client.EndConnect($ar)
            $client.Close()
            return $true
        }
        $client.Close()
        return $false
    } catch {
        return $false
    }
}

function Find-ClaudeWindow {
    $pids = [uint32[]]@(Get-Process chrome, msedge -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($pids.Count -eq 0) { return [IntPtr]::Zero }
    foreach ($h in [ClaudeTrayWin]::ListWindows($pids)) {
        $t = [ClaudeTrayWin]::GetTitle($h)
        if ($t -eq $UiTitle -or $t -like "*$UiTitle*127.0.0.1*" -or $t -like "127.0.0.1:$DesktopPort*" -or $t -eq 'Selkies') {
            return $h
        }
    }
    return [IntPtr]::Zero
}

function New-CrispHIcon([int]$Size) {
    if (Test-Path -LiteralPath $PngPath) {
        try {
            $src = [System.Drawing.Image]::FromFile($PngPath)
            $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
            $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
            $g.Clear([System.Drawing.Color]::Transparent)
            $g.DrawImage($src, 0, 0, $Size, $Size)
            $g.Dispose()
            $src.Dispose()
            $hIcon = $bmp.GetHicon()
            $bmp.Dispose()
            return $hIcon
        } catch { }
    }
    if (Test-Path -LiteralPath $IcoPath) {
        return [ClaudeTrayWin]::LoadImage([IntPtr]::Zero, $IcoPath, [ClaudeTrayWin]::IMAGE_ICON, $Size, $Size, [ClaudeTrayWin]::LR_LOADFROMFILE)
    }
    return [IntPtr]::Zero
}

$hBigIcon = New-CrispHIcon 48
$hSmallIcon = New-CrispHIcon 24
$hTrayIcon = New-CrispHIcon 32

$trayIconObj = $null
if ($hTrayIcon -ne [IntPtr]::Zero) {
    $trayIconObj = [System.Drawing.Icon]::FromHandle($hTrayIcon)
} elseif (Test-Path -LiteralPath $IcoPath) {
    $trayIconObj = New-Object System.Drawing.Icon($IcoPath)
} else {
    $trayIconObj = [System.Drawing.SystemIcons]::Application
}

function Apply-CrispWindowIcon([IntPtr]$hWnd) {
    if ($hWnd -eq [IntPtr]::Zero) { return }
    if ($hBigIcon -ne [IntPtr]::Zero) {
        $curBig = [ClaudeTrayWin]::SendMessage($hWnd, [ClaudeTrayWin]::WM_GETICON, [IntPtr]1, [IntPtr]0)
        if ($curBig -ne $hBigIcon) {
            [void][ClaudeTrayWin]::SendMessage($hWnd, [ClaudeTrayWin]::WM_SETICON, [IntPtr]1, $hBigIcon)
        }
    }
    if ($hSmallIcon -ne [IntPtr]::Zero) {
        $curSmall = [ClaudeTrayWin]::SendMessage($hWnd, [ClaudeTrayWin]::WM_GETICON, [IntPtr]0, [IntPtr]0)
        if ($curSmall -ne $hSmallIcon) {
            [void][ClaudeTrayWin]::SendMessage($hWnd, [ClaudeTrayWin]::WM_SETICON, [IntPtr]0, $hSmallIcon)
        }
    }
}

function Open-OrFocusClaude {
    $h = Find-ClaudeWindow
    if ($h -ne [IntPtr]::Zero) {
        if ([ClaudeTrayWin]::IsIconic($h)) {
            [void][ClaudeTrayWin]::ShowWindow($h, 9)
        } else {
            [void][ClaudeTrayWin]::ShowWindow($h, 3)
        }
        [void][ClaudeTrayWin]::SetForegroundWindow($h)
        Apply-CrispWindowIcon $h
    } elseif (Test-Path -LiteralPath $LaunchVbs) {
        Start-Process -FilePath 'wscript.exe' -ArgumentList "`"$LaunchVbs`""
    }
}

function Hide-ClaudeToTray {
    $h = Find-ClaudeWindow
    if ($h -ne [IntPtr]::Zero) {
        [void][ClaudeTrayWin]::PostMessage($h, [ClaudeTrayWin]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero)
    }
}

$menu = New-Object System.Windows.Forms.ContextMenuStrip

$itemStatus = New-Object System.Windows.Forms.ToolStripMenuItem('● 洛杉矶隔离舱运行中')
$itemStatus.Enabled = $false

$itemOpen = New-Object System.Windows.Forms.ToolStripMenuItem('打开 / 唤出 Claude Code')
$itemOpen.Font = New-Object System.Drawing.Font($itemOpen.Font, [System.Drawing.FontStyle]::Bold)
$itemOpen.Add_Click({ Open-OrFocusClaude })

$itemHide = New-Object System.Windows.Forms.ToolStripMenuItem('隐藏窗口到托盘（后台继续跑任务）')
$itemHide.Add_Click({ Hide-ClaudeToTray })

$sep1 = New-Object System.Windows.Forms.ToolStripSeparator
$sep2 = New-Object System.Windows.Forms.ToolStripSeparator

$itemStop = New-Object System.Windows.Forms.ToolStripMenuItem('Claude 遣返洛杉矶（彻底关闭后台）')
$itemStop.Add_Click({
    if (Test-Path -LiteralPath $StopVbs) {
        Start-Process -FilePath 'wscript.exe' -ArgumentList "`"$StopVbs`""
    }
    $script:notify.Visible = $false
    [System.Windows.Forms.Application]::ExitThread()
})

[void]$menu.Items.Add($itemStatus)
[void]$menu.Items.Add($sep1)
[void]$menu.Items.Add($itemOpen)
[void]$menu.Items.Add($itemHide)
[void]$menu.Items.Add($sep2)
[void]$menu.Items.Add($itemStop)

$notify = New-Object System.Windows.Forms.NotifyIcon
if ($trayIconObj) { $notify.Icon = $trayIconObj }
$notify.Text = 'Claude Code · 洛杉矶隔离舱运行中'
$notify.ContextMenuStrip = $menu
$notify.Visible = $true

$notify.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        Open-OrFocusClaude
    }
})

$script:hadWindow = $false
$script:shownHideTip = $false
$script:tickCount = 0
$script:portMissCount = 0

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1200
$timer.Add_Tick({
    $script:tickCount++

    if (Test-Path -LiteralPath $StopFlag) {
        $timer.Stop()
        $notify.Visible = $false
        [System.Windows.Forms.Application]::ExitThread()
        return
    }

    $h = Find-ClaudeWindow
    if ($h -ne [IntPtr]::Zero) {
        $script:hadWindow = $true
        $itemHide.Enabled = $true
        Apply-CrispWindowIcon $h
    } else {
        $itemHide.Enabled = $false
        if ($script:hadWindow) {
            $script:hadWindow = $false
            if (-not $script:shownHideTip -and (Test-TcpPort '127.0.0.1' $DesktopPort 300)) {
                $script:shownHideTip = $true
                $notify.BalloonTipTitle = 'Claude Code 已在托盘后台继续运行'
                $notify.BalloonTipText = '窗口已收起，后台任务不会中断；点击右下角 Claude 图标随时唤回。'
                $notify.ShowBalloonTip(3000)
            }
        }
    }

    if (($script:tickCount % 8) -eq 0) {
        if (Test-TcpPort '127.0.0.1' $DesktopPort 350) {
            $script:portMissCount = 0
        } else {
            $script:portMissCount++
            if ($script:portMissCount -ge 2) {
                $timer.Stop()
                $notify.Visible = $false
                [System.Windows.Forms.Application]::ExitThread()
                return
            }
        }
    }
})
$timer.Start()

try {
    [System.Windows.Forms.Application]::Run()
} finally {
    try { $timer.Stop(); $timer.Dispose() } catch { }
    try { $notify.Visible = $false; $notify.Dispose() } catch { }
    try { $menu.Dispose() } catch { }
    if ($hBigIcon -ne [IntPtr]::Zero) { [void][ClaudeTrayWin]::DestroyIcon($hBigIcon) }
    if ($hSmallIcon -ne [IntPtr]::Zero) { [void][ClaudeTrayWin]::DestroyIcon($hSmallIcon) }
    if ($hTrayIcon -ne [IntPtr]::Zero) { [void][ClaudeTrayWin]::DestroyIcon($hTrayIcon) }
    try { $mutex.ReleaseMutex() } catch { }
    try { $mutex.Dispose() } catch { }
}
