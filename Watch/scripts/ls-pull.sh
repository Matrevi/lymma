#!/bin/zsh
# 从 iPhone（已同步的训练）和 Apple Watch（尚未同步的训练）拉取原始数据，并在 Mac 上生成完整分析报告
source "${0:A:h}/_common.sh"
OUT="$ROOT/captures/pull-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
phone=$(find_device iOS); watch=$(find_device watchOS)

head1 "1. 拉取数据 → $OUT"
if [[ -n "$phone" ]]; then
  if xcrun devicectl device copy from --device "$phone" --domain-type appDataContainer --domain-identifier "$PHONE_BUNDLE" \
       --source Documents/Sessions --destination "$OUT/phone" >/dev/null 2>&1; then
    ok "iPhone：$(ls "$OUT/phone" 2>/dev/null | grep -c '\.lsms$') 个训练"
  else
    warn "iPhone 拉取失败（App 需至少运行过一次）"
  fi
else
  warn "没找到 iPhone"
fi
if [[ -n "$watch" ]]; then
  if xcrun devicectl device copy from --device "$watch" --domain-type appDataContainer --domain-identifier "$WATCH_BUNDLE" \
       --source Documents/Outbox --destination "$OUT/watch" >/dev/null 2>&1; then
    ok "手表待同步：$(ls "$OUT/watch" 2>/dev/null | grep -cE '\.(lsms|raw)$') 个文件"
  else
    info "手表 Outbox 为空或不可访问（已同步的数据在 iPhone 上）"
  fi
fi
# 手表在收到“传输完成”回调后才删 Outbox；刚同步完就拉取时两边会各有一份，只保留 iPhone 上的
dup=0
for f in "$OUT"/watch/*.lsms(N); do
  if [[ -f "$OUT/phone/${f:t}" ]]; then
    mkdir -p "$OUT/watch-duplicates"; mv "$f" "${f:r}.json"(N) "$OUT/watch-duplicates/" 2>/dev/null; (( dup++ ))
  fi
done
(( dup > 0 )) && info "手表上有 $dup 个训练已同步到 iPhone，跳过重复分析"
if [[ -z $(find "$OUT" \( -name '*.lsms' -o -name '*.raw' \) 2>/dev/null | head -1) ]]; then
  bad "没有拉到训练数据"
  print "  备选：iPhone App → 训练详情 → 右上角分享 → 隔空投送到 Mac，然后运行 scripts/ls-analyze.sh ~/Downloads/<文件>.lsms"
  print "  或：Finder 侧栏选中 iPhone → 文件 → LuckyStar → Sessions 拖到 Mac"
  exit 1
fi

head1 "2. 分析"
build_lscli || { bad "lscli 编译失败"; exit 1; }
srcs=(); for d in phone watch; do [[ -d "$OUT/$d" ]] && srcs+=("$OUT/$d"); done
"$LSCLI" analyze "${srcs[@]}" --out "$OUT/analysis"
print -P "\n%B报告目录：%b$OUT/analysis（每个训练一个文件夹，report.html 为波形与轨迹图）"
