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

capture home dark 24
capture catalog dark 16
capture library light 4
capture profile dark 5
capture home light 10
# Exercise the same navigation route as the widget.
xcrun simctl openurl "$device" "anivibe://anime/16498"
sleep 12
xcrun simctl io "$device" screenshot "screenshots/details-light.png"
