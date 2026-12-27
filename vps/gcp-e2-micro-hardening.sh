#!/usr/bin/env bash
# VPS Hardening & Stability Script for 1 GB RAM Cloud VMs (e.g., GCP e2-micro)
# Part of GoldCage Windows Pro Pack (upstream: https://github.com/jidouqie/goldcage)
#
# Run as root (sudo bash gcp-e2-micro-hardening.sh):
# 1. Adds permanent 1 GiB Swap to prevent OOM kills under peak traffic.
# 2. Enables TCP BBR congestion control (if supported by kernel).
# 3. Checks listening ports so you can cleanly retire legacy Shadowsocks services
#    while keeping modern VLESS-Reality / Hysteria2 on port 443 intact.

set -euo pipefail

echo "=== 1. Check & Configure 1 GiB Swap ==="
if swapon --show | grep -q '/swapfile'; then
  echo "[OK] /swapfile already active."
else
  fallocate -l 1G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=1024
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  if ! grep -q '/swapfile' /etc/fstab; then
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
  fi
  echo "[OK] Created and enabled 1 GiB /swapfile."
fi
free -h

echo ""
echo "=== 2. Enable TCP BBR ==="
CURRENT_CC=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo "unknown")
echo "Current congestion control: ${CURRENT_CC}"
if [ "${CURRENT_CC}" != "bbr" ]; then
  cat > /etc/sysctl.d/99-bbr.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
  sysctl --system >/dev/null
  echo "Updated congestion control: $(sysctl -n net.ipv4.tcp_congestion_control)"
else
  echo "[OK] BBR is already enabled."
fi

echo ""
echo "=== 3. Active Proxy Listening Ports Audit ==="
ss -tulnp | grep -E ':(443|8443|8388)\b' || true
echo ""
echo "[TIP] If you still run legacy Shadowsocks (e.g., port 8443) alongside VLESS-Reality/Hy2 on 443,"
echo "      consider disabling the legacy SS systemd service and closing its cloud firewall rule"
echo "      to reduce active probe exposure and save RAM on e2-micro."
