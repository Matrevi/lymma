#!/bin/zsh
# 带控制台启动手表（或 iPhone）App，实时显示传感器数据，Ctrl-C 结束后自动转成 CSV
# 用法：scripts/ls-console.sh [watch|phone] [--raw]
source "${0:A:h}/_common.sh"
TARGET="${1:-watch}"; RAW=0; [[ "$*" == *--raw* ]] && RAW=1
if [[ "$TARGET" == "phone" ]]; then dev=$(find_device iOS); bundle="$PHONE_BUNDLE"
else dev=$(find_device watchOS); bundle="$WATCH_BUNDLE"; fi
[[ -z "$dev" ]] && { bad "没找到 $TARGET 设备，先运行 scripts/ls-doctor.sh"; exit 1; }

mkdir -p "$ROOT/captures"
LOG="$ROOT/captures/console-$TARGET-$(date +%Y%m%d-%H%M%S).log"
finish() {
  trap - INT TERM EXIT
  print -P "\n%B日志：%b$LOG"
  if grep -q '^\[LS\] ' "$LOG" 2>/dev/null && build_lscli; then "$LSCLI" log2csv "$LOG"; fi
  exit 0
}
trap finish INT TERM EXIT

print -P "%B启动 $bundle（$dev），Ctrl-C 结束%b"
(( RAW )) || print "  （10Hz 的 [LS] 原始行只写入日志；加 --raw 在屏幕上也显示）"
if (( RAW )); then
  xcrun devicectl device process launch --device "$dev" --terminate-existing --console "$bundle" 2>&1 | tee "$LOG"
else
  xcrun devicectl device process launch --device "$dev" --terminate-existing --console "$bundle" 2>&1 | tee "$LOG" | grep --line-buffered -v '^\[LS\] '
fi
