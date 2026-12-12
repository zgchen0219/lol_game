#!/usr/bin/env bash
# Safe 1-password SSH deployer for Anima Swarm Relay Server.
# - Uploads ONLY into isolated /opt/anima_swarm_relay/
# - Does NOT enable systemd / autostart
# - Does NOT start the server or touch any existing processes
# Usage: bash server/deploy_relay.sh user@host [port=9080]
set -euo pipefail

TARGET="${1:?用法: deploy_relay.sh user@host [port]}"
RELAY_PORT="${2:-9080}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REMOTE_DIR="/opt/anima_swarm_relay"
CTL_SOCK="/tmp/anima_deploy_ssh_$$.sock"

cleanup() {
  ssh -S "$CTL_SOCK" -O exit "$TARGET" >/dev/null 2>&1 || true
  rm -f "$CTL_SOCK"
}
trap cleanup EXIT

echo "🔐 正在连接 $TARGET（只需输入一次 SSH 密码，全程不会动原有进程、不设自启）..."
ssh -M -S "$CTL_SOCK" -fN -o ControlPersist=60 -o StrictHostKeyChecking=accept-new "$TARGET"

echo "📦 创建独立目录 $REMOTE_DIR 并上传 relay_server.py 与手动启停脚本 relay_ctl.sh ..."
ssh -S "$CTL_SOCK" "$TARGET" "mkdir -p '$REMOTE_DIR'"
scp -o ControlPath="$CTL_SOCK" "$SCRIPT_DIR/relay_server.py" "$SCRIPT_DIR/relay_ctl.sh" "$TARGET:$REMOTE_DIR/"

echo "🔍 检查远端环境（Python 版本、端口 $RELAY_PORT 占用与防火墙状态，只读不改动）..."
ssh -S "$CTL_SOCK" "$TARGET" "chmod +x '$REMOTE_DIR/relay_ctl.sh' '$REMOTE_DIR/relay_server.py' && \
  echo '--- Python ---' && python3 --version && \
  echo '--- Port ${RELAY_PORT} Check ---' && (ss -tlnp 2>/dev/null | grep ':${RELAY_PORT} ' || echo 'Port ${RELAY_PORT} is FREE (ready to use)') && \
  echo '--- Firewall Check (read-only) ---' && \
  (command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null || true) && \
  (command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --list-ports 2>/dev/null || true) && \
  ls -lh '$REMOTE_DIR'"

echo ""
echo "✅ 部署完成！（当前未启动、未设自启、未影响服务器任何已有进程）"
echo "👉 你需要联机时，登录服务器手动启动："
echo "   ssh $TARGET '$REMOTE_DIR/relay_ctl.sh start $RELAY_PORT'"
echo "👉 玩完手动关闭："
echo "   ssh $TARGET '$REMOTE_DIR/relay_ctl.sh stop $RELAY_PORT'"
echo "👉 查看状态："
echo "   ssh $TARGET '$REMOTE_DIR/relay_ctl.sh status $RELAY_PORT'"
