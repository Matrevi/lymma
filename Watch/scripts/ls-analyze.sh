#!/bin/zsh
# Mac 端分析：
#   scripts/ls-analyze.sh <.lsms/.raw 文件或目录...>   → captures/analysis/
#   scripts/ls-analyze.sh log2csv <控制台日志>
#   scripts/ls-analyze.sh demo                          → 用合成数据自测整条工具链
source "${0:A:h}/_common.sh"
build_lscli || { bad "lscli 编译失败"; exit 1; }
case "$1" in
  log2csv|analyze) exec "$LSCLI" "$@" ;;
  demo) exec "$LSCLI" demo --out "${LS_OUT:-$ROOT/captures}" ;;
  "") exec "$LSCLI" ;;
  *) exec "$LSCLI" analyze "$@" --out "${LS_OUT:-$ROOT/captures/analysis}" ;;
esac
