#!/usr/bin/env bash
# LuckyStar 社区服务器（本机 Mac）管理脚本
#   scripts/ls-server.sh start     后台启动，并在局域网广播（iPhone 自动发现）
#   scripts/ls-server.sh stop      停止
#   scripts/ls-server.sh restart   重启
#   scripts/ls-server.sh status    状态、局域网地址、数据统计
#   scripts/ls-server.sh log       实时查看日志
#   scripts/ls-server.sh backup    备份数据库和图片到 server/backups/
#   scripts/ls-server.sh run       前台运行（调试用，Ctrl+C 结束）
# 端口默认 8787，可用环境变量 LS_PORT 修改。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRV="$ROOT/server"
DATA="$SRV/data"
PORT="${LS_PORT:-8787}"
PIDF="$DATA/server.pid"
BONJ="$DATA/bonjour.pid"
LOG="$DATA/server.log"
PY="$(command -v python3)"
mkdir -p "$DATA"

c_ok() { printf '\033[32m✓\033[0m %s\n' "$*"; }
c_warn() { printf '\033[33m!\033[0m %s\n' "$*"; }
c_err() { printf '\033[31m✗\033[0m %s\n' "$*"; }

alive() { [[ -f "$1" ]] && kill -0 "$(cat "$1")" 2>/dev/null; }

lan_ips() {
  for i in $(ifconfig -l); do
    ip=$(ipconfig getifaddr "$i" 2>/dev/null || true)
    if [[ -n "$ip" && "$ip" != 127.* ]]; then echo "$i $ip"; fi
  done
  return 0
}

start() {
  if alive "$PIDF"; then c_ok "服务器已经在运行（pid $(cat "$PIDF")）"; status; return; fi
  if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    c_err "端口 $PORT 被其他程序占用：$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN | tail -1 | awk '{print $1" pid "$2}')"
    exit 1
  fi
  nohup "$PY" -u "$SRV/luckystar_server.py" --port "$PORT" --data "$DATA" >>"$LOG" 2>&1 &
  echo $! >"$PIDF"
  for _ in $(seq 1 30); do
    curl -fsS "http://127.0.0.1:$PORT/api/health" >/dev/null 2>&1 && break
    sleep 0.2
  done
  if ! curl -fsS "http://127.0.0.1:$PORT/api/health" >/dev/null 2>&1; then
    c_err "启动失败，日志："; tail -20 "$LOG"; exit 1
  fi
  c_ok "服务器已启动（pid $(cat "$PIDF")）"
  # Bonjour 广播：iPhone App 在同一局域网内自动发现，不用手动输入 IP
  if ! alive "$BONJ"; then
    nohup dns-sd -R "LuckyStar" _luckystar._tcp local "$PORT" path=/api >/dev/null 2>&1 &
    echo $! >"$BONJ"
  fi
  c_ok "已在局域网广播服务 _luckystar._tcp"
  status
}

stop() {
  local any=0
  for f in "$PIDF" "$BONJ"; do
    if alive "$f"; then kill "$(cat "$f")" 2>/dev/null || true; any=1; fi
    rm -f "$f"
  done
  [[ $any == 1 ]] && c_ok "已停止" || c_warn "服务器没有在运行"
}

status() {
  if alive "$PIDF"; then
    c_ok "运行中（pid $(cat "$PIDF")，端口 $PORT）"
    curl -fsS "http://127.0.0.1:$PORT/api/health" 2>/dev/null | "$PY" -c 'import json,sys;d=json.load(sys.stdin);print("  版本 %s · 用户 %s 个" % (d["version"], d["users"]))' || true
  else
    c_warn "没有运行。启动：scripts/ls-server.sh start"
  fi
  echo "  iPhone 可用的地址（与 Mac 在同一局域网 / 热点）："
  lan_ips | while read -r i ip; do echo "    http://$ip:$PORT   （网卡 $i）"; done
  echo "  数据目录：$DATA"
  if [[ -f "$DATA/luckystar.db" ]]; then
    du -sh "$DATA/luckystar.db" "$DATA/media" 2>/dev/null | sed 's/^/    /'
  fi
  fw=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null || true)
  if [[ "$fw" == *enabled* ]]; then
    c_warn "macOS 防火墙已开启：首次有 iPhone 连接时如弹出“是否允许 python3 接受传入连接”，请点「允许」"
  fi
}

backup() {
  local dst="$SRV/backups/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$dst"
  "$PY" - "$DATA/luckystar.db" "$dst/luckystar.db" <<'PYEOF'
import sqlite3, sys
src = sqlite3.connect(sys.argv[1]); dst = sqlite3.connect(sys.argv[2])
src.backup(dst); dst.close(); src.close()
PYEOF
  [[ -d "$DATA/media" ]] && cp -R "$DATA/media" "$dst/"
  c_ok "已备份到 $dst"
}

case "${1:-status}" in
  start) start ;;
  stop) stop ;;
  restart) stop; start ;;
  status) status ;;
  log) tail -f "$LOG" ;;
  backup) backup ;;
  run) exec "$PY" -u "$SRV/luckystar_server.py" --port "$PORT" --data "$DATA" ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
