# GoldCage Windows Pro Pack

[English overview](README.en.md) · [英文技术案例（PDF，3 页）](docs/GoldCage-Windows-Pro-EN-v2.pdf) · [上游项目](https://github.com/jidouqie/goldcage)

这是我为 [GoldCage](https://github.com/jidouqie/goldcage) 开发的非官方 Windows 11 增强套件。它把容器桌面的启动、收起和停机操作整合到 Windows 桌面与系统托盘中，也提供了高分屏下的显示配置。

我在使用 Claude Code 时遇到了两个问题：临时关闭窗口后，希望任务继续运行，回来时能快速恢复桌面；在使用 150% 缩放的笔记本上，串流桌面的文字又有些模糊。下面分别介绍这两部分的设计、安装方法和验证方式。

> **适用范围**：本套件需要已有的 GoldCage 环境，不包含完整桌面镜像。首次使用请先按上游说明完成部署。已有环境请先备份 `.env`、Compose 配置和需要保留的数据，再逐项应用改动。

## 桌面操作

| 你想做什么 | 操作 | 实际行为 |
| --- | --- | --- |
| 开始工作 | 双击桌面的启动快捷方式 | [启动器](windows/launch-claude.ps1)检查本地代理端口，按需启动 Docker Desktop 和容器，再打开桌面窗口 |
| 暂时离开 | 在托盘助手运行时关闭桌面窗口 | [托盘助手](windows/tray-claude.ps1)保留后台会话，容器继续运行 |
| 回到桌面 | 单击系统托盘图标 | 重新显示桌面窗口 |
| 结束工作 | 保存工作后双击停机快捷方式 | [停机脚本](windows/stop-claude.ps1)执行 `docker compose stop`，停止项目容器并退出托盘助手 |

关闭窗口后，后台任务仍会占用系统资源。如果需要释放资源，请使用停机快捷方式。再次启动前，请确认重要文件保存在持久化目录中。

## 显示适配

我的笔记本使用 **2560 × 1600** 分辨率和 **240 Hz** 刷新率。Windows 设置为 150% 缩放时，串流桌面最初按 2 倍像素比渲染。我将像素比调整为 1.5，并将 XFCE 字体设置调整为 144 DPI。调整后，这台设备上的文字显示更清晰。

| 参数 | 本机配置 | 用途 |
| --- | --- | --- |
| Windows 缩放 | 150% | 确定桌面界面的显示比例 |
| `BOX_DPR` | `1.5` | 让串流桌面的像素比与 Windows 缩放比例匹配 |
| `BOX_DPI` | `144` | 调整 XFCE 字体大小 |
| `BOX_SCALE` | `1` | 保持桌面基础缩放为 1 倍 |
| `SELKIES_FRAMERATE` | `240,8-240` | 将串流目标和上限设为 240 fps |

**240 Hz 是屏幕刷新率，240 fps 是串流配置值。** 本项目没有持续帧率基准测试。实际帧率会受编码负载、硬件性能和连接状况影响。其他设备请根据实际缩放比例和刷新率调整参数。

## 安装与验证

以下路径以已有的 GoldCage 项目根目录为基准。桌面控制和显示适配可以分别配置，建议每次只改一部分，确认效果后再继续。

### 1. 添加桌面快捷方式

1. 确认原有 GoldCage 环境能正常启动，并检查 Docker Desktop、Docker Compose 和浏览器是否可用。
2. 将本仓库 [windows 目录](windows/) 中的 PowerShell 和 VBScript 文件复制到目标项目的 `windows` 目录。若存在同名文件，请先比较内容并备份。
3. 检查 [create-shortcuts.ps1](windows/create-shortcuts.ps1) 中的路径和快捷方式名称。确认无误后，在目标项目根目录打开 PowerShell，执行：

   ```powershell
   .\windows\create-shortcuts.ps1
   ```

4. 使用启动快捷方式打开桌面。先在没有重要任务运行时测试关闭窗口、从托盘恢复和停机三项操作。停机后可用 `docker compose ps` 检查运行状态。

### 2. 调整高分屏显示

1. 参考 [环境变量示例](docker/.env.example)，在已有 `.env` 中逐项更新显示参数，保留其他配置。
2. 将 [99-windows-hidpi-fix](docker/99-windows-hidpi-fix) 复制到目标项目的 `windows` 目录，保持 LF 换行和无 BOM 编码。
3. 对照 [Compose 覆盖配置](docker/compose.windows-hidpi.override.yaml)，检查 `desktop` 服务名、文件挂载及环境变量。若项目使用默认的 `compose.yaml` 且没有覆盖文件，可将示例复制到根目录并命名为 `compose.override.yaml`。已有覆盖文件时请合并所需设置，避免覆盖其他服务配置。
4. 在项目根目录运行 `docker compose config --quiet` 检查配置。确认已保存工作并备份容器内需要保留的文件后，再执行以下命令。它会重建桌面容器，中断当前会话。

   ```powershell
   docker compose up -d --force-recreate desktop
   ```

5. 在相同窗口尺寸和浏览器缩放比例下，对比调整前后的终端文字与界面大小。若效果不理想，恢复备份的配置和挂载文件，再重新创建桌面容器。

## 常见问题

| 现象 | 建议检查 |
| --- | --- |
| 启动器提示代理端口不可用 | 核对本机服务状态与项目配置。端口检查失败时，启动器会中止。端口可用仅说明本机连接成功，不能证明完整网络路径或隐私保护效果。 |
| 点击快捷方式后没有出现桌面 | 查看 `%LOCALAPPDATA%\GoldCageLauncher\launcher.log`，区分 Docker 启动、容器启动和浏览器打开三个阶段。 |
| 关闭窗口后找不到托盘图标 | 检查任务栏隐藏图标区域，确认托盘脚本已随启动器运行。再用 `docker compose ps` 确认容器状态。 |
| 文字仍然模糊或字号异常 | 核对 Windows 当前显示器的缩放比例、浏览器缩放和容器中的显示参数。多显示器环境下，请在同一块屏幕上比较。 |
| 拖动窗口时不流畅 | 分别检查宿主机负载和串流状态。仅凭屏幕刷新率或目标帧率无法判断实际输出。 |

## 其他模块与使用边界

仓库还包含 [Clash Verge 配置示例](clash-verge/)、[宿主机桥接工具](host-bridge/) 和 [云服务器维护脚本](vps/)。这些模块可能改变网络路由、主机访问权限或服务器配置。使用前请逐项审阅脚本、确认权限和恢复方式。仅在本人有权管理的环境中使用，并遵守网络和相关服务的使用规则。

反馈问题时，请说明 Windows 版本、Docker 版本、显示器缩放比例和复现步骤。分享日志或截图前，请移除账号、密钥、代理地址和其他私人信息。请勿上传完整的 `.env` 文件。

## 项目来源与许可

感谢 **吉豆茄（jidouqie）** 开发 [GoldCage](https://github.com/jidouqie/goldcage)。双容器架构、Selkies 桌面镜像和 `box-check` 等核心组件来自上游。本仓库主要提供 Windows 启停脚本、托盘集成、显示配置和排障文档。

本增强套件采用 [MIT 许可证](LICENSE)。使用或分发上游组件时，请遵守其许可要求并保留原作者署名。
