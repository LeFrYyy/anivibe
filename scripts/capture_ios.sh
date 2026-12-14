#!/bin/bash
# GitHub macOS runner only. Use its clean simulator with no account or saved library.
set -euo pipefail

app=build-simulator/Build/Products/Debug-iphonesimulator/Anivibe.app
bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
choices = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(map(int, runtime.split(".iOS-")[1].split("-")))
    for device in devices:
        if device["name"].startswith("iPhone") and version >= (17,):
            choices.append((version[0] >= 26, version, device["name"].endswith(" Pro"), device["udid"]))
print(max(choices)[-1])
')
if [[ "${1:-}" == "boot" ]]; then
    xcrun simctl boot "$device"
    exit 0
fi
mkdir -p screenshots
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
xcrun simctl status_bar "$device" override --time "9:41" --batteryState charged --batteryLevel 100 || true

capture() {
    local tab=$1 mode=$2 delay=$3
    SIMCTL_CHILD_ANIVIBE_PREVIEW_TAB="$tab" xcrun simctl launch --terminate-running-process \
        "$device" "$bundle" -settings.appearance "$mode" -AppleLanguages '(ru)' -AppleLocale ru_RU
    sleep "$delay"
    xcrun simctl io "$device" screenshot "screenshots/$tab-$mode.png"
}

capture library light 22
capture home dark 24
capture catalog dark 16
capture profile dark 5
capture home light 10
# Exercise the same navigation route as the widget.
xcrun simctl openurl "$device" "anivibe://anime/16498"
sleep 12
xcrun simctl io "$device" screenshot "screenshots/details-light.png"

# A populated library uses List, while an empty one uses ContentUnavailableView.
# Exercise the populated layout only in the clean CI simulator's guest account.
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    xcrun simctl terminate "$device" "$bundle"
    container=$(xcrun simctl get_app_container "$device" "$bundle" data)
    python3 - "$container" <<'PY'
import json
import sys
from pathlib import Path

library = Path(sys.argv[1]) / "Library/Application Support/Anivibe/library.json"
library.parent.mkdir(parents=True, exist_ok=True)
entries = [
    dict(anime=dict(id=i, title=f"Тестовый тайтл {i}", episodeCount=12),
         status="watching" if i <= 12 else "planned", isFavorite=i == 1,
         isDeleted=False, updatedAt=f"2026-01-{i:02}T00:00:00Z")
    for i in range(1, 16)
]
with library.open("x", encoding="utf-8") as file:
    json.dump(dict(version=2, entries=entries, progress=[], history=[]), file)
with library.with_name("background.jpg").open("xb") as background:
    background.write(Path("docs/community-media-preview.jpg").read_bytes())
PY
    SIMCTL_CHILD_ANIVIBE_PREVIEW_TAB=library xcrun simctl launch "$device" "$bundle" \
        -settings.appearance dark -settings.accentHex FF8A24 -AppleLanguages '(ru)' -AppleLocale ru_RU
    sleep 18
    xcrun simctl io "$device" screenshot "screenshots/library-dark.png"
fi
