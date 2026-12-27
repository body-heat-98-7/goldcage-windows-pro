# GoldCage Host Bridge — Hardened Loopback-Only Windows OpenSSH Setup
# Part of GoldCage Windows Pro Pack (upstream: https://github.com/jidouqie/goldcage)
# Run as Administrator in Windows PowerShell.
#
# What this script does:
# 1. Installs OpenSSH Server fast via official Microsoft-signed Win32-OpenSSH MSI
#    (bypasses Windows Update "Add-WindowsCapability" 0% stall!).
# 2. Configures `sshd_config` strictly to:
#      - ListenAddress 127.0.0.1 (loopback-only; unreachable from LAN/WAN)
#      - PubkeyAuthentication yes
#      - PasswordAuthentication no (zero password login!)
# 3. Generates an Ed25519 key pair inside the GoldCage container (`/config/.ssh/id_ed25519`),
#    registers the public key in Windows `administrators_authorized_keys` (with strict ACLs),
#    and writes `/config/.ssh/config` with `AddressFamily inet` (fixes Docker IPv6 timeout!).

#Requires -RunAsAdministrator
param(
    [string]$ContainerName = 'goldcage-desktop-1',
    [string]$WindowsUser = $env:USERNAME,
    [string]$OpenSshVersion = 'v9.8.3.0p2-Beta'
)

$ErrorActionPreference = 'Stop'

Write-Host "=== 1/4 检查或安装官方签名 Win32-OpenSSH Server ===" -ForegroundColor Cyan
$sshdSvc = Get-Service -Name sshd -ErrorAction SilentlyContinue
if (-not $sshdSvc) {
    $msiUrl = "https://github.com/PowerShell/Win32-OpenSSH/releases/download/$OpenSshVersion/OpenSSH-Win64-$OpenSshVersion.msi"
    $msiPath = Join-Path $env:TEMP "OpenSSH-Win64.msi"
    Write-Host "Downloading official Win32-OpenSSH MSI..."
    Invoke-WebRequest -Uri $msiUrl -OutFile $msiPath -UseBasicParsing
    $sig = Get-AuthenticodeSignature $msiPath
    if ($sig.Status -ne 'Valid') {
        throw "MSI signature check failed: $($sig.Status)"
    }
    Write-Host "Verified signature: $($sig.SignerCertificate.Subject)" -ForegroundColor Green
    $p = Start-Process msiexec.exe -ArgumentList "/i `"$msiPath`" ADDLOCAL=Server /qn /norestart" -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "msiexec failed with code $($p.ExitCode)" }
    Remove-Item $msiPath -Force -ErrorAction SilentlyContinue
}

Write-Host "=== 2/4 加固 sshd_config（仅 127.0.0.1 + 禁用密码登录） ===" -ForegroundColor Cyan
$cfgPath = 'C:\ProgramData\ssh\sshd_config'
if (-not (Test-Path $cfgPath)) {
    Start-Service sshd
    Start-Sleep -Seconds 2
}
$cfg = Get-Content $cfgPath -Raw -Encoding UTF8

function Set-SshDirective([string]$Text, [string]$Key, [string]$Val) {
    if ($Text -match "(?m)^#?\s*$Key\b.*$") {
        return [regex]::Replace($Text, "(?m)^#?\s*$Key\b.*$", "$Key $Val", 1)
    }
    return ($Text.TrimEnd() + "`r`n$Key $Val`r`n")
}

$cfg = Set-SshDirective $cfg 'ListenAddress' '127.0.0.1'
$cfg = Set-SshDirective $cfg 'Port' '22'
$cfg = Set-SshDirective $cfg 'PubkeyAuthentication' 'yes'
$cfg = Set-SshDirective $cfg 'PasswordAuthentication' 'no'
$cfg = Set-SshDirective $cfg 'KbdInteractiveAuthentication' 'no'
Set-Content -Path $cfgPath -Value $cfg -Encoding UTF8

Set-Service -Name sshd -StartupType Automatic
Restart-Service sshd

Write-Host "=== 3/4 在容器内生成 Ed25519 密钥并写入宿主机授权列表 ===" -ForegroundColor Cyan
$genCmd = @'
mkdir -p /config/.ssh && chmod 700 /config/.ssh
if [ ! -f /config/.ssh/id_ed25519 ]; then
  ssh-keygen -t ed25519 -N "" -f /config/.ssh/id_ed25519 -C "goldcage-winhost"
fi
cat /config/.ssh/id_ed25519.pub
'@ -replace "`r`n", "`n"
$pubKey = ($genCmd | docker exec -i $ContainerName bash).Trim() | Select-Object -Last 1
if ($pubKey -notmatch '^ssh-ed25519 ') {
    throw "Failed to read Ed25519 public key from container $ContainerName"
}

$authKeys = 'C:\ProgramData\ssh\administrators_authorized_keys'
if (-not (Test-Path $authKeys)) {
    New-Item -ItemType File -Path $authKeys -Force | Out-Null
}
$existing = Get-Content $authKeys -ErrorAction SilentlyContinue
if ($existing -notcontains $pubKey) {
    Add-Content -Path $authKeys -Value $pubKey -Encoding ASCII
}
# Strict NTFS ACL required by Windows OpenSSH for administrators_authorized_keys
icacls.exe $authKeys /inheritance:r /grant "Administrators:F" /grant "SYSTEM:F" | Out-Null

Write-Host "=== 4/4 写入容器 /config/.ssh/config（锁定 IPv4 避开 Docker IPv6 超时） ===" -ForegroundColor Cyan
$sshCfg = @"
Host winhost
    HostName host.docker.internal
    User $WindowsUser
    Port 22
    AddressFamily inet
    IdentityFile /config/.ssh/id_ed25519
    IdentitiesOnly yes
    StrictHostKeyChecking accept-new
    ServerAliveInterval 30
"@ -replace "`r`n", "`n"

$writeCfgCmd = "cat > /config/.ssh/config <<'EOF'`n$sshCfg`nEOF`nchmod 600 /config/.ssh/config && chown -R 1000:1000 /config/.ssh"
$writeCfgCmd | docker exec -i $ContainerName bash

Write-Host "=== 验证容器 -> 宿主机 SSH 连通性 ===" -ForegroundColor Green
docker exec -u 1000 $ContainerName ssh -o BatchMode=yes winhost "hostname && whoami"
Write-Host "配置完成！现在 Claude Code 可在容器内通过 `ssh winhost` 安全执行宿主机任务。" -ForegroundColor Green
