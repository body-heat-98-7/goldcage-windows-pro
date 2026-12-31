# GoldCage Windows Pro Pack 🪟✨

[English overview](README.en.md) · [Technical case study (PDF, English)](docs/GoldCage-Windows-Pro-EN-v2.pdf)

> **Windows 11 高分高刷本（2.5K 150% / 240Hz）专用的 [GoldCage（金丝笼）](https://github.com/jidouqie/goldcage) 增强套件与工程排障指南**

[![Upstream](https://img.shields.io/badge/Upstream-jidouqie%2Fgoldcage-orange)](https://github.com/jidouqie/goldcage)
[![Platform](https://img.shields.io/badge/Platform-Windows%2011%20%2B%20Docker-blue)]()
[![License](https://img.shields.io/badge/License-MIT-green)](LICENSE)

## 🙏 上游致谢（Credits）

本仓库**不是** GoldCage 本体，而是基于开源项目 **[`jidouqie/goldcage`（作者：吉豆茄）](https://github.com/jidouqie/goldcage)** 在 Windows 11 真实日常使用中打磨出来的**非官方外围增强脚本与网络/显示/体验优化包**。

- 所有核心双容器零泄漏隔离架构、DMI/machine-id 伪装、Selkies 桌面镜像与 `box-check` 均归功于原作者 **jidouqie**。
- 本仓库**完整保留**上游项目的署名声明与壁纸，不含任何去除原作者标识的脚本。使用本增强包前，请先从官方仓库部署好 [jidouqie/goldcage](https://github.com/jidouqie/goldcage)。

---

## 🎯 解决了哪 6 个 Windows 痛点？

| 痛点 | 默认体验 | 本增强包方案 |
|---|---|---|
| **1. 2.5K 150% 缩放发糊 + 帧率受限** | Selkies 误判 2× DPR 二次缩放 + 回环 4 Mbps 拥塞限速，文字发虚、拖动卡顿 | **1:1 物理像素对齐**（`BOX_DPR=1.5` + `XFCE 144 DPI`）+ 关闭回环拥塞控制 + `CRF 8 / PaintOver 5` + **240Hz** 近无损串流 |
| **2. Clash 规则模式与隔离舱冲突** | 开全局影响国内日常软件，开规则又担心隔离舱漏 IP | Clash Verge Rev **独立本地监听端口 `127.0.0.1:7896`** 绑定专属美区组，宿主机照常规则模式，容器 100% 物理锁死单美区出口 |
| **3. 晚高峰单线抽风 + TCP 套 TCP 断流** | 直连美西偶发丢包，传统 `VLESS→VLESS` 双层 TCP 链式代理在晚高峰也会连带超时 | **6 路纯美区同出口 IP 自动故障转移（20s 探测）**：引入 **`Hy2(UDP/QUIC) → VLESS(TCP)`** 跨协议链式代理，避开 TCP-over-TCP 拥塞崩溃，全程不切出口 IP |
| **4. 任务栏图标发糊 + 关窗口没法后台跑** | Chrome 独立窗口关闭后任务栏残留或任务难找回，且缓存覆盖任务栏图标 | **原生 Windows 系统托盘助手**（零第三方依赖）：点右上角 `×` 收进托盘后台继续跑任务、左键秒唤回、常驻 `HICON` 守护高清任务栏图标 |
| **5. 每次开关都要敲命令、怕忘关泄漏** | 手动确认代理 → 开 Docker → `docker compose up/stop` | 桌面双图标一键操作：**启动器**（代理未开自动阻断防泄漏 + 自动唤醒 Docker）+ **安全停机器（"Claude遣返洛杉矶"）**（保留登录态一键停机） |
| **6. 隔离舱里如何安全调用本机 GPU/代码？** | 容器与宿主机隔离，无法直接跑本机 CUDA / 独立显卡 / 编译环境 | 仅映射干净代码目录（如 `D:\workspace` → `/workspace/code`）+ **仅监听 `127.0.0.1:22` 的 Ed25519 纯密钥 Windows OpenSSH**（含绕过 Windows Update 0% 卡死的一键 MSI 安装脚本） |

---

## 📁 目录结构

```text
goldcage-windows-pro/
├── README.md
├── LICENSE
├── docker/
│   ├── compose.windows-hidpi.override.yaml   # 1:1 HiDPI + 240Hz 近无损 Docker Compose 覆盖配置
│   ├── .env.example                          # 环境变量模板（含不同 Windows 缩放比例速查）
│   └── 99-windows-hidpi-fix                  # 容器启动自动注入脚本（Unix LF，保留上游署名）
├── clash-verge/
│   ├── merge-listener.yaml                   # Clash Verge Rev 全局扩展覆写（7896 专属防泄漏端口）
│   └── enhance-chained-la.js                 # 全局扩展脚本（清旧 SS + 6 路 Hy2/VLESS 同 IP 故障转移）
├── windows/
│   ├── launch-claude.ps1 / .vbs              # 一键启动器（防泄漏预检 + 唤醒 Docker + 托盘拉起）
│   ├── stop-claude.ps1 / .vbs                # 一键安全停机（保留登录态 + 自动退出托盘）
│   ├── tray-claude.ps1 / .vbs                # 原生系统托盘助手（后台跑任务 + 48x48 HICON 守护）
│   └── create-shortcuts.ps1                  # 一键在桌面生成启动/停机快捷方式
├── host-bridge/
│   ├── setup-winhost-ssh.ps1                 # 本机 127.0.0.1:22 Ed25519 纯密钥 OpenSSH 一键配置
│   └── CLAUDE.md.template                    # 放入容器 /config/.claude/CLAUDE.md 的宿主机桥接规范
├── vps/
│   ├── gcp-e2-micro-hardening.sh             # VPS 1 GiB Swap + BBR + 停用明文/旧协议加固脚本
│   └── README.md                             # 节点优化与防抽风说明
└── docs/
    └── X_LONG_ARTICLE.md                     # 完整折腾实录与技术复盘长文
```

---

## 🚀 快速上手（5 分钟套用到已有 GoldCage）

### 1. 配置 Clash Verge Rev 专属防泄漏端口（`7896`）
1. 在 Clash Verge Rev → **订阅** → **全局扩展覆写配置（Merge）** 中粘入 [`clash-verge/merge-listener.yaml`](clash-verge/merge-listener.yaml)。
2. 在 **全局扩展脚本（Script）** 中粘入 [`clash-verge/enhance-chained-la.js`](clash-verge/enhance-chained-la.js)，按顶部 `CONFIG` 改成你自己的节点名，点击**重新激活订阅**。
3. 验证 `127.0.0.1:7896` 出口 IP 是否锁死在你的美国节点：
   ```powershell
   curl.exe --proxy http://127.0.0.1:7896 https://api.ipify.org
   ```

### 2. 套用 Windows 1:1 HiDPI + 240Hz 无损画质
1. 将 `docker/99-windows-hidpi-fix` 复制到你的 GoldCage 目录下的 `windows/`（确保文件为 **Unix LF** 换行且无 BOM）。
2. 参考 [`docker/.env.example`](docker/.env.example) 更新 `.env`（150% 缩放对应 `BOX_DPR=1.5`、`BOX_DPI=144`、`BOX_SCALE=1`）。
3. 将 [`docker/compose.windows-hidpi.override.yaml`](docker/compose.windows-hidpi.override.yaml) 合并到你的 `compose.yaml`（或直接作为 `compose.override.yaml` 使用），执行：
   ```powershell
   docker compose up -d --force-recreate desktop
   ```

### 3. 安装桌面一键启动 / 托盘驻留 / 一键停机
1. 将 `windows/` 下的 6 个 `.ps1` / `.vbs` 文件复制到 GoldCage 的 `windows/` 目录（可自备官方 `claude.png` / `claude.ico` 放同目录以获得最佳图标锐度）。
2. 右键以 PowerShell 运行 `windows/create-shortcuts.ps1`，即可在桌面生成一键启动与停机快捷方式。

### 4. 可选：安全桥接宿主机代码目录与 GPU（`ssh winhost`）
1. 在 `.env` 中设置 `CODE_DIR=D:/workspace`（仅暴露干净工作目录，不挂整个 C 盘或桌面）。
2. 以管理员身份运行 [`host-bridge/setup-winhost-ssh.ps1`](host-bridge/setup-winhost-ssh.ps1)（自动走微软官方签名 Win32-OpenSSH MSI，避开 Windows Update 可选功能 0% 卡死，仅监听 `127.0.0.1:22`，强制 Ed25519 密钥登录）。
3. 将 [`host-bridge/CLAUDE.md.template`](host-bridge/CLAUDE.md.template) 放入容器 `/config/.claude/CLAUDE.md`，并在容器 `/config/.ssh/config` 中加上 `AddressFamily inet` 避开 Docker IPv6 连接超时陷阱。

---

## ⚠️ 合规与订阅避坑说明

- **严守环境隔离**：容器内保持 `en_US.UTF-8` 与美西时区，不要在容器里切简体中文界面或登录国内服务；永远在容器内运行 `box-check` 确认出口 IP。
- **关于 iOS 礼品卡订阅与 Persona KYC**：即便零 IPv6/DNS/WebRTC 泄漏、拔卡飞行模式全绿，**新号 + 机房 IP（Hosting ASN）** 在 2026 年首次订阅时仍极易触发第三方 Persona 身份验证，且即便 Persona 初审通过，后端异步风控仍可能随后 `on hold` / 封禁。切勿购买任何“代过 KYC / 接码”黑产；如果无法正常使用，可先取消 App Store 自动续费，并在 Apple 官方 `reportaproblem.apple.com` 提交全额退款（**注意：选「未收到 App 内购买项目」会过滤掉订阅订单，必须选「其他」才能勾中月付订阅并附上说明提交**）。

---

## 📄 License

[MIT](LICENSE) — 自由使用与二次修改，请保留对上游项目 [jidouqie/goldcage](https://github.com/jidouqie/goldcage) 的署名致谢。
