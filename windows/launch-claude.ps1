# GoldCage One-Click Claude Launcher (Windows)
# Part of GoldCage Windows Pro Pack (upstream: https://github.com/jidouqie/goldcage)
# Checks Clash dedicated anti-leak port (default 7896) -> wakes Docker Desktop -> starts GoldCage -> opens standalone maximized window + system tray helper.

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$IcoPath = Join-Path $PSScriptRoot 'claude.ico'
$TrayVbs = Join-Path $PSScriptRoot 'tray-claude.vbs'
$EnvFile = Join-Path $Root '.env'
$LogFile = Join-Path $env:LOCALAPPDATA 'GoldCageLauncher\launcher.log'
$StopFlag = Join-Path $env:LOCALAPPDATA 'GoldCageLauncher\tray.stop'
$ProfileDir = Join-Path $env:LOCALAPPDATA 'GoldCageLauncher\chrome-profile'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $LogFile) | Out-Null

function Write-Log([string]$msg) {
    try {
        $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        Add-Content -LiteralPath $LogFile -Value "[$ts] $msg" -Encoding UTF8
    } catch { }
}

# Single-instance guard
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\GoldCageClaudeLauncher', [ref]$createdNew)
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

public static class ClaudeWin {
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
    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern IntPtr LoadImage(IntPtr hInst, string lpszName, uint uType, int cxDesired, int cyDesired, uint fuLoad);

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

    public static void ApplyIcon(IntPtr hWnd, string icoPath) {
        if (string.IsNullOrEmpty(icoPath)) return;
        IntPtr hBig = LoadImage(IntPtr.Zero, icoPath, IMAGE_ICON, 48, 48, LR_LOADFROMFILE);
        IntPtr hSmall = LoadImage(IntPtr.Zero, icoPath, IMAGE_ICON, 24, 24, LR_LOADFROMFILE);
        if (hBig != IntPtr.Zero) SendMessage(hWnd, WM_SETICON, (IntPtr)1, hBig);
        if (hSmall != IntPtr.Zero) SendMessage(hWnd, WM_SETICON, (IntPtr)0, hSmall);
    }
}
"@

# Refresh PATH so docker.exe is always found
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
$Url = "http://127.0.0.1:$DesktopPort"
$ProxyPort = 7896
$proxyUrlVal = Get-EnvValue 'PROXY_URL' ''
if ($proxyUrlVal -match ':(\d+)$') {
    $ProxyPort = [int]$Matches[1]
}

function Test-TcpPort([string]$HostName, [int]$Port, [int]$TimeoutMs = 500) {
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

function Test-WebReady([string]$TargetUrl, [int]$TimeoutMs = 1200) {
    try {
        $req = [System.Net.HttpWebRequest]::Create($TargetUrl)
        $req.Timeout = $TimeoutMs
        $req.ReadWriteTimeout = $TimeoutMs
        $req.Method = 'GET'
        $req.Proxy = $null
        $resp = $req.GetResponse()
        $code = [int]$resp.StatusCode
        $resp.Close()
        return ($code -ge 200 -and $code -lt 400)
    } catch {
        return $false
    }
}

function Run-SilentProcess([string]$FilePath, [string]$Arguments, [string]$WorkDir = $Root, [int]$TimeoutSec = 120, [scriptblock]$OnTick = $null) {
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
        Start-Sleep -Milliseconds 120
    }
    return $p.ExitCode
}

function Get-BrowserExe {
    return @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}

function Get-DockerDesktopExe {
    return @(
        (Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\Docker Desktop.exe'),
        (Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}

function Find-ExistingClaudeWindow {
    $pids = [uint32[]]@(Get-Process chrome, msedge -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($pids.Count -eq 0) { return [IntPtr]::Zero }
    foreach ($h in [ClaudeWin]::ListWindows($pids)) {
        $t = [ClaudeWin]::GetTitle($h)
        if ($t -eq $UiTitle -or $t -like "*$UiTitle*127.0.0.1*" -or $t -like "127.0.0.1:$DesktopPort*") {
            return $h
        }
    }
    return [IntPtr]::Zero
}

function Ensure-TrayHelper {
    if (Test-Path -LiteralPath $StopFlag) {
        Remove-Item -LiteralPath $StopFlag -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $TrayVbs) {
        Start-Process -FilePath 'wscript.exe' -ArgumentList "`"$TrayVbs`""
    }
}

function Open-ClaudeAppWindow {
    Ensure-TrayHelper
    $existing = Find-ExistingClaudeWindow
    if ($existing -ne [IntPtr]::Zero) {
        if ([ClaudeWin]::IsIconic($existing)) {
            [void][ClaudeWin]::ShowWindow($existing, 9)
        } else {
            [void][ClaudeWin]::ShowWindow($existing, 3)
        }
        [void][ClaudeWin]::SetForegroundWindow($existing)
        if (Test-Path -LiteralPath $IcoPath) {
            [ClaudeWin]::ApplyIcon($existing, $IcoPath)
        }
        return
    }

    $browser = Get-BrowserExe
    if (-not $browser) {
        Start-Process $Url
        return
    }

    New-Item -ItemType Directory -Force -Path $ProfileDir | Out-Null
    $beforePids = [uint32[]]@(Get-Process chrome, msedge -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    $beforeWins = if ($beforePids.Count -gt 0) { [ClaudeWin]::ListWindows($beforePids) } else { @() }

    $argList = @(
        "--app=$Url",
        "--user-data-dir=`"$ProfileDir`"",
        '--no-first-run',
        '--no-default-browser-check',
        '--start-maximized'
    )
    Start-Process -FilePath $browser -ArgumentList $argList

    for ($i = 0; $i -lt 120; $i++) {
        Start-Sleep -Milliseconds 100
        $curPids = [uint32[]]@(Get-Process chrome, msedge -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
        if ($curPids.Count -eq 0) { continue }
        $curWins = [ClaudeWin]::ListWindows($curPids)
        $hit = $curWins | Where-Object { $beforeWins -notcontains $_ } | Select-Object -First 1
        if ($hit) {
            [void][ClaudeWin]::ShowWindow($hit, 3)
            [void][ClaudeWin]::SetForegroundWindow($hit)
            if (Test-Path -LiteralPath $IcoPath) {
                [ClaudeWin]::ApplyIcon($hit, $IcoPath)
            }
            break
        }
    }
}

function Show-Alert([string]$Title, [string]$Body) {
    [void][System.Windows.Forms.MessageBox]::Show(
        $Body,
        $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
}

$splash = $null
$lblStatus = $null
$lblSub = $null
$progress = $null

function Show-Splash([string]$StatusText, [string]$SubText = '正在自动检查代理并准备隔离环境，请稍候...') {
    if ($null -eq $script:splash) {
        $f = New-Object System.Windows.Forms.Form
        $f.Text = 'Claude Code'
        $f.Size = New-Object System.Drawing.Size(430, 150)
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
                $pic.Location = New-Object System.Drawing.Point(24, 28)
                $pic.Size = New-Object System.Drawing.Size(48, 48)
                $pic.SizeMode = 'Zoom'
                $iconObj = New-Object System.Drawing.Icon($IcoPath, 48, 48)
                $pic.Image = $iconObj.ToBitmap()
                $panel.Controls.Add($pic)
            } catch { }
        }

        $title = New-Object System.Windows.Forms.Label
        $title.Text = 'Claude Code · 洛杉矶专属隔离舱'
        $title.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 11.5, [System.Drawing.FontStyle]::Bold)
        $title.ForeColor = [System.Drawing.Color]::FromArgb(217, 119, 87)
        $title.Location = New-Object System.Drawing.Point(86, 22)
        $title.Size = New-Object System.Drawing.Size(320, 26)
        $panel.Controls.Add($title)

        $st = New-Object System.Windows.Forms.Label
        $st.Text = $StatusText
        $st.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
        $st.ForeColor = [System.Drawing.Color]::FromArgb(240, 240, 242)
        $st.Location = New-Object System.Drawing.Point(86, 54)
        $st.Size = New-Object System.Drawing.Size(320, 22)
        $panel.Controls.Add($st)

        $sub = New-Object System.Windows.Forms.Label
        $sub.Text = $SubText
        $sub.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
        $sub.ForeColor = [System.Drawing.Color]::FromArgb(160, 160, 170)
        $sub.Location = New-Object System.Drawing.Point(86, 80)
        $sub.Size = New-Object System.Drawing.Size(320, 22)
        $panel.Controls.Add($sub)

        $pb = New-Object System.Windows.Forms.ProgressBar
        $pb.Style = 'Marquee'
        $pb.MarqueeAnimationSpeed = 25
        $pb.Location = New-Object System.Drawing.Point(24, 116)
        $pb.Size = New-Object System.Drawing.Size(380, 10)
        $panel.Controls.Add($pb)

        $script:splash = $f
        $script:lblStatus = $st
        $script:lblSub = $sub
        $script:progress = $pb
        $f.Show()
    } else {
        $script:lblStatus.Text = $StatusText
        if ($SubText) { $script:lblSub.Text = $SubText }
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Close-Splash {
    if ($null -ne $script:splash) {
        try {
            $script:splash.Close()
            $script:splash.Dispose()
        } catch { }
        $script:splash = $null
    }
}

$pump = { [System.Windows.Forms.Application]::DoEvents() }

try {
    Write-Log "=== Launch requested ==="

    if ((Test-TcpPort '127.0.0.1' $ProxyPort 400) -and (Test-WebReady $Url 900)) {
        Write-Log "Fast path: proxy $ProxyPort and web $Url already ready."
        Open-ClaudeAppWindow
        exit 0
    }

    Show-Splash "1/3 检查洛杉矶专属代理端口 ($ProxyPort)..." "确保零泄漏防线已开启"
    $proxyOk = Test-TcpPort '127.0.0.1' $ProxyPort 600
    if (-not $proxyOk) {
        for ($w = 0; $w -lt 8; $w++) {
            Start-Sleep -Milliseconds 500
            & $pump
            if (Test-TcpPort '127.0.0.1' $ProxyPort 500) {
                $proxyOk = $true
                break
            }
        }
    }
    if (-not $proxyOk) {
        Write-Log "Proxy port $ProxyPort unavailable. Aborting."
        Close-Splash
        Show-Alert '请先打开梯子（Clash Verge）' "未检测到专属洛杉矶代理端口 127.0.0.1:$ProxyPort。`n`n为防止暴露真实 IP，已阻止启动隔离舱。`n请先打开 Clash Verge（确认规则模式 + 虚拟网卡/代理已开启），然后再点桌面上的 Claude Code 图标。"
        exit 1
    }

    Show-Splash "2/3 检查 Docker 引擎状态..." "若刚开机将自动后台唤醒 Docker Desktop"
    $dockerOk = ((Run-SilentProcess 'docker' 'info' $Root 15 $pump) -eq 0)
    if (-not $dockerOk) {
        $dockerExe = Get-DockerDesktopExe
        if (-not $dockerExe) {
            Close-Splash
            Show-Alert '找不到 Docker Desktop' '未找到 Docker Desktop.exe，请先手动打开 Docker Desktop 后再试。'
            exit 1
        }
        $runningDocker = Get-Process 'Docker Desktop' -ErrorAction SilentlyContinue
        if (-not $runningDocker) {
            Write-Log "Starting Docker Desktop: $dockerExe"
            Start-Process -FilePath $dockerExe
        }
        Show-Splash "2/3 正在自动唤醒 Docker Desktop..." "开机首次启动大约需要 15–30 秒，请稍候"
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalSeconds -lt 120) {
            Start-Sleep -Milliseconds 1200
            & $pump
            if ((Run-SilentProcess 'docker' 'info' $Root 10 $pump) -eq 0) {
                $dockerOk = $true
                break
            }
        }
        if (-not $dockerOk) {
            Write-Log "Docker engine timeout."
            Close-Splash
            Show-Alert 'Docker 启动超时' 'Docker Desktop 超过 2 分钟仍未就绪，请检查右下角托盘里的 Docker 图标（如有登录欢迎页点右上角 Skip）后再试。'
            exit 1
        }
    }

    Show-Splash "3/3 正在启动洛杉矶隔离桌面..." "透明代理网关 + 隔离容器启动中"
    Write-Log "Running docker compose up -d"
    $rc = Run-SilentProcess 'docker' 'compose up -d' $Root 90 $pump
    if ($rc -ne 0) {
        Write-Log "docker compose up -d failed with code $rc"
        Close-Splash
        Show-Alert '启动隔离舱失败' "docker compose up -d 返回错误码 $rc，请检查 Docker 状态后重试。"
        exit 1
    }

    $webOk = $false
    $swWeb = [System.Diagnostics.Stopwatch]::StartNew()
    while ($swWeb.Elapsed.TotalSeconds -lt 60) {
        & $pump
        if (Test-WebReady $Url 1000) {
            $webOk = $true
            break
        }
        Start-Sleep -Milliseconds 400
    }
    if (-not $webOk) {
        Write-Log "Web desktop $Url timed out."
        Close-Splash
        Show-Alert '连接隔离桌面超时' "容器已启动，但 $Url 暂未响应，请稍等几秒再双击一次图标。"
        exit 1
    }

    Write-Log "All ready. Opening Claude app window."
    Close-Splash
    Open-ClaudeAppWindow
} catch {
    Write-Log "Unexpected error: $($_.Exception.Message)"
    Close-Splash
    Show-Alert '启动异常' "发生未预期错误：$($_.Exception.Message)"
} finally {
    Close-Splash
    try { $mutex.ReleaseMutex() } catch { }
    try { $mutex.Dispose() } catch { }
}
