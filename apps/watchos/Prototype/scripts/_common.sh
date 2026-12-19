#!/bin/zsh
# 公共函数：所有 ls-*.sh 脚本共用
set -o pipefail
ROOT="${0:A:h:h}"                      # apps/watchos/Prototype/
KIT="${ROOT:h}/Packages/MotionKit"       # 算法包（手表产品、原型共用）
MOBILE="${ROOT:h:h}/ios/Prototype"               # 手机 App 工程（内嵌手表 App，部署用）
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
PBX="$MOBILE/LymmaMobile.xcodeproj/project.pbxproj"
DD="$ROOT/build/DerivedData"
LSCLI="$KIT/.build/release/lscli"

autoload -U colors && colors
ok()   { print -P "  %F{green}✔%f $*"; }
bad()  { print -P "  %F{red}✘%f $*"; FAILS=$((FAILS+1)); }
warn() { print -P "  %F{yellow}!%f $*"; }
info() { print -P "  %F{cyan}›%f $*"; }
head1(){ print -P "\n%B$*%b"; }
FAILS=0

# 从工程读取 Bundle ID（改过前缀也能自动跟上）
PHONE_BUNDLE=$(grep -m1 -E 'PRODUCT_BUNDLE_IDENTIFIER = [^;]+;' "$PBX" | grep -v watchkitapp | sed -E 's/.*= ([^;]+);/\1/' | tr -d '"')
WATCH_BUNDLE="${PHONE_BUNDLE}.watchkitapp"

# 列出设备：每行 平台|标识|名称|系统版本|连接方式|隧道|开发者模式|配对
list_devices() {
  local json="${TMPDIR:-/tmp}/ls-devices-$$.json"
  xcrun devicectl list devices -j "$json" >/dev/null 2>&1 || { rm -f "$json"; return 1; }
  python3 -I - "$json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for dev in d.get("result", {}).get("devices", []):
    hp, dp, cp = dev.get("hardwareProperties", {}), dev.get("deviceProperties", {}), dev.get("connectionProperties", {})
    if hp.get("reality") == "simulated": continue   # 模拟器不是真机，不能当作部署目标
    print("|".join(str(x) for x in [
        hp.get("platform", "?"), dev.get("identifier", "?"), dp.get("name", "?"), dp.get("osVersionNumber", "?"),
        cp.get("transportType", "-"), cp.get("tunnelState", "-"), dp.get("developerModeStatus", "-"), cp.get("pairingState", "-")]))
PY
  rm -f "$json"
}

# device_udid iOS|watchOS → 硬件 UDID（xcodebuild -destination id= 用）
device_udid() {
  local json="${TMPDIR:-/tmp}/ls-udid-$$.json"
  xcrun devicectl list devices -j "$json" >/dev/null 2>&1 || { rm -f "$json"; return 1; }
  python3 -I - "$json" "$1" <<'PY'
import json, sys
for dev in json.load(open(sys.argv[1])).get("result", {}).get("devices", []):
    hp = dev.get("hardwareProperties", {})
    if hp.get("reality") == "simulated": continue   # 模拟器不是真机
    if str(hp.get("platform", "")).lower() == sys.argv[2].lower() and hp.get("udid"):
        print(hp["udid"]); break
PY
  rm -f "$json"
}

# find_device iOS|watchOS → 打印第一个设备的 identifier
find_device() {
  list_devices 2>/dev/null | awk -F'|' -v p="$1" 'tolower($1)==tolower(p){print $2; exit}'
}

# 证书里的团队 ID（OU 字段）
team_ids() {
  security find-certificate -a -c "Apple Development" -p 2>/dev/null | python3 -I -c '
import sys, subprocess, re
seen = set()
for chunk in sys.stdin.read().split("-----END CERTIFICATE-----"):
    if "BEGIN CERTIFICATE" not in chunk: continue
    pem = chunk.strip() + "\n-----END CERTIFICATE-----\n"
    out = subprocess.run(["openssl", "x509", "-noout", "-subject"], input=pem.encode(), capture_output=True).stdout.decode()
    m = re.search(r"OU\s*=\s*([A-Z0-9]{10})", out)
    if m and m.group(1) not in seen:
        seen.add(m.group(1)); print(m.group(1))
'
}

build_lscli() {
  if [[ ! -x "$LSCLI" || -n $(find "$KIT/Sources" -newer "$LSCLI" -name '*.swift' 2>/dev/null | head -1) ]]; then
    (cd "$KIT" && swift build -c release --product lscli 2>&1 | grep -E "error|Compiling lscli|Build complete" | tail -3)
  fi
  [[ -x "$LSCLI" ]]
}
