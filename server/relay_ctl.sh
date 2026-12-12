#!/usr/bin/env bash
# Anima Swarm Relay Server — Manual Control Script (NO auto-start, NO systemd, isolated PID)
# Usage: ./relay_ctl.sh {start|stop|status|log} [port]
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${2:-9080}"
PID_FILE="$DIR/relay.pid"
LOG_FILE="$DIR/relay.log"

is_running() {
  if [ -f "$PID_FILE" ]; then
    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

case "${1:-status}" in
  start)
    if is_running; then
      echo "Already running (PID $(cat "$PID_FILE"))."
      exit 0
    fi
    if ss -tln 2>/dev/null | grep -q ":${PORT} "; then
      echo "ERROR: Port ${PORT} is already in use by another process! Aborting without touching it."
      ss -tlnp 2>/dev/null | grep ":${PORT} " || true
      exit 1
    fi
    nohup python3 "$DIR/relay_server.py" --host 0.0.0.0 --port "$PORT" > "$LOG_FILE" 2>&1 &
    NEW_PID=$!
    echo "$NEW_PID" > "$PID_FILE"
    sleep 0.6
    if kill -0 "$NEW_PID" 2>/dev/null; then
      echo "✅ Anima Swarm Relay started manually (PID $NEW_PID, port $PORT)."
      echo "   Health check: curl http://127.0.0.1:${PORT}/health"
      echo "   Local URL:   ws://127.0.0.1:${PORT}"
    else
      echo "❌ Failed to start relay server. Recent log:"
      tail -n 20 "$LOG_FILE" || true
      rm -f "$PID_FILE"
      exit 1
    fi
    ;;
  stop)
    if ! is_running; then
      echo "Relay server is not running."
      rm -f "$PID_FILE"
      exit 0
    fi
    PID="$(cat "$PID_FILE")"
    kill "$PID" 2>/dev/null || true
    sleep 0.4
    if kill -0 "$PID" 2>/dev/null; then
      kill -9 "$PID" 2>/dev/null || true
    fi
    rm -f "$PID_FILE"
    echo "🛑 Stopped Anima Swarm Relay (PID $PID). Other processes untouched."
    ;;
  status)
    if is_running; then
      PID="$(cat "$PID_FILE")"
      echo "🟢 RUNNING (PID $PID, port $PORT)"
      curl -s "http://127.0.0.1:${PORT}/health" 2>/dev/null && echo "" || true
    else
      echo "⚪ STOPPED (not auto-started; run '$0 start' when you want to play co-op)"
    fi
    ;;
  log)
    tail -n 40 "$LOG_FILE" 2>/dev/null || echo "(No log file yet)"
    ;;
  *)
    echo "Usage: $0 {start|stop|status|log} [port=9080]"
    exit 1
    ;;
esac
