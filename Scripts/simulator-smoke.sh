#!/usr/bin/env bash
set -euo pipefail
temp_dir="${RUNNER_TEMP:?}"
export APPLETODO_SIM_DEVICE APPLETODO_SIM_RUNTIME
xcrun simctl list --json > "$temp_dir/apple-todo-simulators.json"
selection=$(python3 - "$temp_dir/apple-todo-simulators.json" <<'PY'
import json
import os
import sys
with open(sys.argv[1]) as file:
    inventory = json.load(file)
name = os.environ['APPLETODO_SIM_DEVICE']
version = os.environ['APPLETODO_SIM_RUNTIME']
runtime = next((item for item in inventory['runtimes']
                if item['isAvailable'] and item['name'].startswith('iOS ') and item['version'] == version), None)
device_type = next((item for item in inventory['devicetypes'] if item['name'] == name), None)
if not runtime or not device_type:
    sys.exit(f'Required simulator is missing: {name}, iOS/iPadOS {version}')
print(device_type['identifier'], runtime['identifier'])
PY
)
read -r device_type runtime <<< "$selection"
simulator=$(xcrun simctl create "AppleTodo CI" "$device_type" "$runtime")

xcrun simctl boot "$simulator"
xcrun simctl bootstatus "$simulator" -b
xcodebuild -project AppleTodo.xcodeproj -scheme AppleTodo -configuration Debug \
  -destination "id=$simulator" -derivedDataPath "$temp_dir/simulator-build" \
  CODE_SIGNING_ALLOWED=NO build
app="$temp_dir/simulator-build/Build/Products/Debug-iphonesimulator/AppleTodo.app"
xcrun simctl install "$simulator" "$app"
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
xcrun simctl launch "$simulator" "$bundle_id"
sleep 3
xcrun simctl spawn "$simulator" launchctl list | awk -v bundle="$bundle_id" \
  '$1 ~ /^[0-9]+$/ && index($0, "UIKitApplication:" bundle "[") { running=1 } END { exit !running }' 
xcrun simctl io "$simulator" screenshot "$temp_dir/apple-todo-screen.png"
