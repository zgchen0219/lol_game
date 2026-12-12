#!/usr/bin/env bash
# ==============================================================================
# 幻灵狂潮 (Anima Swarm) — 2核2G 云服务器一键部署脚本 (systemd 守护进程版)
# 适用系统：Ubuntu / Debian / CentOS / Alibaba Cloud Linux / TencentOS
# 依赖要求：仅需系统自带的 python3 (>= 3.8)，无需安装 pip 包、Docker 或 Godot！
#
# 使用方法（在服务器上以 root 执行）：
#   scp server/relay_server.py server/deploy_systemd.sh root@relay.example.com:/opt/
#   ssh root@relay.example.com "bash /opt/deploy_systemd.sh 9080"
# ==============================================================================
set -euo pipefail

PORT="${1:-9080}"
INSTALL_DIR="/opt/anima_swarm_relay"
SERVICE_FILE="/etc/systemd/system/anima-swarm-relay.service"

if ! command -v python3 >/dev/null 2>&1; then
  echo "❌ 未检测到 python3，请先执行 apt install -y python3 或 yum install -y python3"
  exit 1
fi

mkdir -p "${INSTALL_DIR}"
SCRIPT_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/relay_server.py"
if [[ -f "${SCRIPT_SRC}" ]]; then
  cp -f "${SCRIPT_SRC}" "${INSTALL_DIR}/relay_server.py"
fi
chmod +x "${INSTALL_DIR}/relay_server.py"

cat > "${SERVICE_FILE}" <<EOF
[Unit]
Description=Anima Swarm 1-4P Private Room WebSocket Relay Server
After=network.target

[Service]
Type=simple
WorkingDirectory=${INSTALL_DIR}
ExecStart=/usr/bin/env python3 ${INSTALL_DIR}/relay_server.py --host 0.0.0.0 --port ${PORT} --max-rooms 2
Restart=always
RestartSec=2
LimitNOFILE=8192

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now anima-swarm-relay.service

echo "=================================================================="
echo "✅ 幻灵狂潮联机中继服已成功启动并设为开机自启！"
echo "   监听地址: ws://0.0.0.0:${PORT}"
echo "   健康检查: curl http://127.0.0.1:${PORT}/health"
echo "   查看日志: journalctl -u anima-swarm-relay -f"
echo ""
echo "⚠️  重要提醒：请前往【阿里云 / 腾讯云 控制台 -> 安全组 / 防火墙】"
echo "   放行入方向 TCP 端口：${PORT}"
echo "   随后在游戏大厅输入 ws://relay.example.com:${PORT} 即可创建 4 位房间码开黑！"
echo "=================================================================="
