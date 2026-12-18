#!/bin/zsh
# 编译并无线安装到 iPhone + Apple Watch，然后启动 App
# 用法：scripts/ls-deploy.sh [团队ID] [--bundle com.你的前缀.luckystar] [--rename-only] [--no-launch]
source "${0:A:h}/_common.sh"
TEAM="" NEWBUNDLE="" LAUNCH=1 RENAME_ONLY=0
while (( $# )); do
  case "$1" in
    --bundle) NEWBUNDLE="$2"; shift 2 ;;
    --rename-only) RENAME_ONLY=1; shift ;;
    --no-launch) LAUNCH=0; shift ;;
    -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
    *) TEAM="$1"; shift ;;
  esac
done

if [[ -n "$NEWBUNDLE" && "$NEWBUNDLE" != "$PHONE_BUNDLE" ]]; then
  head1 "修改 Bundle ID：$PHONE_BUNDLE → $NEWBUNDLE"
  sed -i '' "s/${PHONE_BUNDLE//./\\.}/$NEWBUNDLE/g" "$PBX"
  sed -i '' "s/${PHONE_BUNDLE//./\\.}/$NEWBUNDLE/g" "$ROOT/LuckyStarWatch.xcodeproj/project.pbxproj"
  PHONE_BUNDLE="$NEWBUNDLE"; WATCH_BUNDLE="$NEWBUNDLE.watchkitapp"
  ok "iPhone：$PHONE_BUNDLE  手表：$WATCH_BUNDLE"
fi
if (( RENAME_ONLY )); then
  [[ -z "$NEWBUNDLE" ]] && { bad "--rename-only 需要配合 --bundle 新ID 使用"; exit 1; }
  info "只修改了 Bundle ID，回到 Xcode 查看签名是否正常"
  exit 0
fi

[[ -z "$TEAM" ]] && TEAM="${LS_TEAM:-}"
[[ -z "$TEAM" ]] && TEAM=$(grep -m1 -E 'DEVELOPMENT_TEAM = [A-Z0-9]{10};' "$PBX" | sed -E 's/.*= ([A-Z0-9]+);/\1/')
if [[ -z "$TEAM" ]]; then
  teams=($(team_ids))
  if (( ${#teams} == 1 )); then TEAM=${teams[1]}
  elif (( ${#teams} > 1 )); then bad "有多个团队：${teams[*]}，请指定：scripts/ls-deploy.sh <团队ID>"; exit 1
  else bad "没有开发证书。先在 Xcode → 设置 → Apple 账户 登录，再运行 scripts/ls-doctor.sh"; exit 1; fi
fi
info "团队：$TEAM"

head1 "1. 查找设备"
phone=$(find_device iOS); watch=$(find_device watchOS)
[[ -n "$phone" ]] && ok "iPhone $phone" || { bad "没找到 iPhone，先运行 scripts/ls-doctor.sh"; exit 1; }
[[ -n "$watch" ]] && ok "Apple Watch $watch" || warn "暂未发现手表：iPhone 装好后会按「Watch App → 自动安装」推送，或稍后重跑本脚本"

head1 "2. 编译（首次会自动创建描述文件，约 1~3 分钟）"
mkdir -p "$ROOT/build"
LOG="$ROOT/build/deploy-build.log"
# 指定具体 iPhone 作为目标：Xcode 会把它（和已配对的手表）登记到团队，才能生成描述文件
UDID=$(device_udid iOS)
DEST="generic/platform=iOS"; [[ -n "$UDID" ]] && DEST="id=$UDID"
info "编译目标：$DEST"
# 手表也要登记到团队，手表 App 的描述文件里才会包含它；先单独以手表为目标编译一次
WUDID=$(device_udid watchOS)
if [[ -n "$WUDID" ]]; then
  info "登记手表并生成手表描述文件：id=$WUDID"
  if ! xcodebuild -project "$MOBILE/LuckyStar.xcodeproj" -scheme LuckyStarWatch -configuration Debug \
    -destination "id=$WUDID" -derivedDataPath "$DD" \
    DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates -allowProvisioningDeviceRegistration build > "$ROOT/build/deploy-watch-build.log" 2>&1; then
    warn "手表目标编译未成功（手表需开启开发者模式、解锁）："
    grep -E "error:|Developer Mode|not available|ineligible" "$ROOT/build/deploy-watch-build.log" | sort -u | head -6 | sed 's/^/      /'
  else
    ok "手表已登记"
  fi
fi
if ! xcodebuild -project "$MOBILE/LuckyStar.xcodeproj" -scheme LuckyStar -configuration Debug \
  -destination "$DEST" -derivedDataPath "$DD" \
  DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates -allowProvisioningDeviceRegistration build > "$LOG" 2>&1; then
  bad "编译失败，关键错误："
  grep -E "error:|requires a provisioning profile|No Account|not available" "$LOG" | sort -u | head -15 | sed 's/^/      /'
  info "完整日志：$LOG"
  info "常见原因：Bundle ID 已被别人注册 → 加 --bundle com.你的名字.luckystar；免费账号需先在 Xcode 里手动 Run 一次生成描述文件"
  exit 1
fi
APP="$DD/Build/Products/Debug-iphoneos/LuckyStar.app"
ok "编译成功：$APP"

head1 "3. 安装"
if xcrun devicectl device install app --device "$phone" "$APP" > "$ROOT/build/install-phone.log" 2>&1; then
  ok "iPhone 安装完成"
else
  bad "iPhone 安装失败（iPhone 需解锁；首次需在 设置 → 通用 → VPN与设备管理 信任开发者）"
  tail -5 "$ROOT/build/install-phone.log" | sed 's/^/      /'
fi
if [[ -n "$watch" ]]; then
  if xcrun devicectl device install app --device "$watch" "$APP/Watch/LuckyStarWatch.app" > "$ROOT/build/install-watch.log" 2>&1; then
    ok "Apple Watch 安装完成"
  else
    warn "手表直装失败（手表需解锁、靠近 iPhone）；也可在 iPhone「Watch」App → LuckyStar → 安装"
    tail -5 "$ROOT/build/install-watch.log" | sed 's/^/      /'
  fi
fi

if (( LAUNCH )); then
  head1 "4. 启动"
  xcrun devicectl device process launch --device "$phone" --terminate-existing "$PHONE_BUNDLE" >/dev/null 2>&1 \
    && ok "iPhone App 已启动（进入「实时监测」页）" || warn "iPhone App 启动失败，请手动打开"
  if [[ -n "$watch" ]]; then
    xcrun devicectl device process launch --device "$watch" --terminate-existing "$WATCH_BUNDLE" >/dev/null 2>&1 \
      && ok "手表 App 已启动" || warn "手表 App 启动失败，请在手表上手动打开 LuckyStar"
  fi
fi

print -P "\n%F{green}%B下一步：%b%f"
print "  scripts/ls-console.sh watch     # 带控制台启动手表 App，实时看传感器数据（Ctrl-C 结束并生成 CSV）"
print "  手表：LuckyStar → 传感器自检 → 开始测试训练 → 做 5~10 次动作 → 结束"
print "  scripts/ls-pull.sh              # 拉回训练原始数据并生成分析报告"
