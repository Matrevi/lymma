#!/bin/zsh
# 真机无线调试前的环境自检：Xcode / 证书 / 设备连接 / 开发者模式 / 算法自测
source "${0:A:h}/_common.sh"
QUICK=0; [[ "$1" == "--quick" ]] && QUICK=1

head1 "1. Xcode"
if [[ -d "$DEVELOPER_DIR" ]]; then
  ok "$(xcodebuild -version 2>/dev/null | head -1)（$DEVELOPER_DIR）"
  [[ "$(xcode-select -p)" == *CommandLineTools* ]] && warn "系统默认指向 CommandLineTools；脚本已自动改用 Xcode。想全局修复可运行：sudo xcode-select -s /Applications/Xcode.app"
  xcodebuild -showsdks 2>/dev/null | grep -q watchos && ok "watchOS SDK 已安装" || bad "缺少 watchOS SDK：Xcode → 设置 → Components 安装 watchOS"
else
  bad "找不到 Xcode：$DEVELOPER_DIR"
fi

head1 "2. 签名"
n=$(security find-identity -v -p codesigning 2>/dev/null | grep -c "Apple Development")
if (( n > 0 )); then
  ok "找到 $n 个 Apple Development 证书"
  teams=($(team_ids))
  (( ${#teams} )) && info "团队 ID：${teams[*]}（部署时用：scripts/ls-deploy.sh ${teams[1]}）"
else
  bad "没有开发证书 → Xcode → 设置 → Apple 账户，登录 Apple ID；然后打开工程，在 LuckyStar 和 LuckyStarWatch 两个 target 的 Signing & Capabilities 里选团队（首次会自动生成证书）"
fi
team_in_proj=$(grep -m1 -E 'DEVELOPMENT_TEAM = [A-Z0-9]{10};' "$PBX" | sed -E 's/.*= ([A-Z0-9]+);/\1/')
[[ -n "$team_in_proj" ]] && ok "工程已设置团队 $team_in_proj" || info "工程里未设团队（ls-deploy.sh 会通过参数传入，或在 Xcode 里选）"
info "Bundle ID：$PHONE_BUNDLE / $WATCH_BUNDLE（被占用时用 ls-deploy.sh --bundle 你的前缀 修改）"

head1 "3. 设备"
devs=$(list_devices)
if [[ -z "$devs" ]]; then
  bad "没有发现任何设备"
else
  print "$devs" | while IFS='|' read -r plat id name ver trans tunnel dev pair; do
    line="$plat · $name · 系统 $ver · 连接 $trans/$tunnel · 开发者模式 $dev · $pair"
    if [[ "$tunnel" == "connected" ]]; then ok "$line"; else warn "$line"; fi
    [[ "$dev" == "disabled" ]] && bad "$name 未开启开发者模式"
  done
fi
phone=$(find_device iOS); watch=$(find_device watchOS)
[[ -n "$phone" ]] && ok "iPhone：$phone" || bad "没找到 iPhone"
[[ -n "$watch" ]] && ok "Apple Watch：$watch" || bad "没找到 Apple Watch"
if [[ -z "$phone" || -z "$watch" ]]; then
  cat <<'TXT'

    无线调试准备步骤：
    ① iPhone 用数据线连 Mac 一次 → iPhone 上点「信任」
    ② iPhone：设置 → 隐私与安全性 → 开发者模式 → 打开（会重启）
    ③ Xcode → Window → Devices and Simulators → 选中 iPhone → 勾选「Connect via network」
       之后拔线，Mac 与 iPhone 在同一 Wi‑Fi 即可无线调试
    ④ Apple Watch：保持解锁、戴在手上、蓝牙/Wi‑Fi 开启，靠近 iPhone
       Watch：设置 → 隐私与安全性 → 开发者模式 → 打开（重启后确认）
       Xcode 的 Devices 窗口会在 iPhone 下方显示手表，首次需要等待“准备设备”完成
    ⑤ 重新运行：scripts/ls-doctor.sh
TXT
fi

if (( ! QUICK )); then
  head1 "4. 算法自测（Mac 上运行，约 10 秒）"
  if (cd "$ROOT/Packages/MotionKit" && swift test 2>&1 | grep -qE "Executed [0-9]+ tests, with 0 failures"); then
    ok "MotionKit 单元测试通过（计次 / 分组 / 行程 / 速度 / 手腕角度 / 编解码）"
  else
    bad "单元测试失败：cd Packages/MotionKit && swift test 查看详情"
  fi
  head1 "5. Mac 分析工具"
  if build_lscli; then ok "lscli 已就绪：$LSCLI"; else bad "lscli 编译失败"; fi
fi

print
if (( FAILS == 0 )); then print -P "%F{green}%B全部通过，可以运行 scripts/ls-deploy.sh 部署到真机%b%f"
else print -P "%F{red}%B有 $FAILS 项需要处理，见上方 ✘%b%f"; fi
exit $FAILS
