#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
# Builds the companion target via the phone target's Embed Watch Content dependency.
xcodebuild -project RepMate.xcodeproj -scheme RepMate -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/DerivedData" \
  CODE_SIGNING_ALLOWED=NO build
phone="DerivedData/Build/Products/Debug-iphoneos/RepMate.app"
watch="$phone/Watch/RepMateWatch.app"
test -x "$phone/RepMate" && test -x "$watch/RepMateWatch" || { echo 'Missing application executable'; exit 1; }
test "$(plutil -extract CFBundleIdentifier raw "$phone/Info.plist")" = \
     "$(plutil -extract WKCompanionAppBundleIdentifier raw "$watch/Info.plist")"
echo "Verified iPhone app, embedded Watch app and companion identifier."
