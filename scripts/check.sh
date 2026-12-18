#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
cmp AGENTS.md CLAUDE.md
plutil -lint RepMate.xcodeproj/project.pbxproj apps/*/Info.plist apps/*/Health.entitlements
python3 - <<'PY'
from pathlib import Path
import plistlib
import re

paths = [Path(p) for p in ("README.md", "AGENTS.md", "CLAUDE.md")]
for root in ("docs", "assets", "marketing", "services"):
    paths.extend(Path(root).rglob("*.md"))
for path in paths:
    for target in re.findall(r'\]\(([^)]+)\)', path.read_text()):
        if target.startswith(("https://", "http://", "#")):
            continue
        if not (path.parent / target.partition("#")[0]).exists():
            raise SystemExit(f"{path}: missing {target}")
print(f"Validated local links in {len(paths)} documents.")
for platform in ("Phone", "Watch"):
    root = Path("apps") / platform
    entitlements = plistlib.loads((root / "Health.entitlements").read_bytes())
    info = plistlib.loads((root / "Info.plist").read_bytes())
    assert entitlements.get("com.apple.developer.healthkit") is True
    assert info.get("NSHealthShareUsageDescription")
    if platform == "Phone":
        assert info.get("NSCameraUsageDescription")
    else:
        assert info.get("NSHealthUpdateUsageDescription") and info.get("NSMotionUsageDescription")
        assert "workout-processing" in info["WKBackgroundModes"]
print("HealthKit, motion and camera configuration present.")
PY
swift test --package-path packages/RepCore
