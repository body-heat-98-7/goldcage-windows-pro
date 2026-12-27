# VPS 稳定性加固与防晚高峰抽风指南

在 1 GB 内存的小型云主机（如 GCP `e2-micro`）上长期稳定运行独享线路时，建议按以下 3 步加固：

## 1. 清理高危旧协议（Shadowsocks），仅保留 443 现代协议
- 同一台机器如果同时挂着旧版 Shadowsocks（如 `8443`）与 VLESS-Reality / Hysteria2（`443`），不仅浪费 1 GB 宝贵内存，更容易招致探测与端口干扰。
- 做法：在云控制台禁用旧协议防火墙规则，并在 VPS 内停用对应 systemd 服务（保留 `443 TCP/UDP`）。

## 2. 给 1 GB 内存机器加上永久 1 GiB Swap + 开启 TCP BBR
在目标 VPS 上运行本目录下的 [`gcp-e2-micro-hardening.sh`](gcp-e2-micro-hardening.sh)：
```bash
sudo bash gcp-e2-micro-hardening.sh
```

## 3. 多跳中转防晚高峰抽风（Hy2 UDP → VLESS TCP）
实测晚高峰（20:00–23:00）国内运营商常对单一公网 IP 的 TCP 443 或 UDP 443 轮流做 QoS 丢包：
- 仅直连美西：丢包严重甚至超时；
- 亚洲 TCP（VLESS）→ 美西 TCP（VLESS）：在晚高峰存在 **TCP-over-TCP** 抖动放大；
- **最佳实践**：亚洲 **Hysteria2 (UDP/QUIC)** 作为第一跳，经云厂商跨洋内网骨干转发至美西 **VLESS (TCP)** 落地——彻底避开双层 TCP 拥塞崩溃，同时保持 **100% 固定美西出口 IP**（配合 `clash-verge/enhance-chained-la.js` 自动 6 路故障转移，20 秒自动切线无感续命）。
