#!/usr/bin/env bash
set -euo pipefail
: "${RUNNER_TEMP:?}" "${APPLETODO_TEAM_ID:?}" "${APPLETODO_BUNDLE_ID:?}"
: "${APPLETODO_CERT_BASE64:?}" "${APPLETODO_CERT_PASSWORD:?}"
: "${APPLETODO_APP_PROFILE_BASE64:?}" "${APPLETODO_LIVE_PROFILE_BASE64:?}"

umask 077
signing_dir=$(mktemp -d "$RUNNER_TEMP/apple-todo-signing.XXXXXX")
keychain="$signing_dir/signing.keychain-db"
profiles="$HOME/Library/MobileDevice/Provisioning Profiles"
xcode_profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
signing_password=$(openssl rand -hex 24)
mkdir -p "$profiles" "$xcode_profiles"
app_uuid=""
live_uuid=""
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  for profile_dir in "$profiles" "$xcode_profiles"; do
    [[ -z "$app_uuid" ]] || rm -f "$profile_dir/$app_uuid.mobileprovision"
    [[ -z "$live_uuid" ]] || rm -f "$profile_dir/$live_uuid.mobileprovision"
  done
  rm -rf "$signing_dir"
}
trap cleanup EXIT

printf '%s' "$APPLETODO_CERT_BASE64" | base64 -D > "$signing_dir/distribution.p12"
printf '%s' "$APPLETODO_APP_PROFILE_BASE64" | base64 -D > "$signing_dir/app.mobileprovision"
printf '%s' "$APPLETODO_LIVE_PROFILE_BASE64" | base64 -D > "$signing_dir/live.mobileprovision"

for profile in app live; do
  security cms -D -i "$signing_dir/$profile.mobileprovision" -o "$signing_dir/$profile.plist"
done
python3 - "$signing_dir" <<'PY'
import datetime
import os
import pathlib
import plistlib
import sys

root = pathlib.Path(sys.argv[1])
team = os.environ["APPLETODO_TEAM_ID"]
bundle = os.environ["APPLETODO_BUNDLE_ID"]
profiles = {}
for name, suffix in (("app", ""), ("live", ".live")):
    profile = plistlib.loads((root / f"{name}.plist").read_bytes())
    app_id = profile["Entitlements"]["application-identifier"]
    if app_id != f"{team}.{bundle}{suffix}" or team not in profile["TeamIdentifier"]:
        sys.exit(f"The {name} profile does not match the requested team and bundle ID.")
    if profile["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        sys.exit(f"The {name} provisioning profile is expired.")
    if not profile.get("ProvisionedDevices") or profile["Entitlements"].get("get-task-allow"):
        sys.exit(f"The {name} profile must be an Ad Hoc distribution profile.")
    profiles[bundle + suffix] = profile["UUID"]
plistlib.dump({
    "method": "release-testing",
    "destination": "export",
    "signingStyle": "manual",
    "signingCertificate": "Apple Distribution",
    "teamID": team,
    "provisioningProfiles": profiles,
}, (root / "ExportOptions.plist").open("wb"))
PY
app_uuid=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$signing_dir/app.plist")
live_uuid=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$signing_dir/live.plist")
for profile_dir in "$profiles" "$xcode_profiles"; do
  cp "$signing_dir/app.mobileprovision" "$profile_dir/$app_uuid.mobileprovision"
  cp "$signing_dir/live.mobileprovision" "$profile_dir/$live_uuid.mobileprovision"
done

security create-keychain -p "$signing_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$signing_password" "$keychain"
security import "$signing_dir/distribution.p12" -P "$APPLETODO_CERT_PASSWORD" -A -t cert -f pkcs12 -k "$keychain"
security set-key-partition-list -S apple-tool:,apple: -k "$signing_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
unset APPLETODO_CERT_BASE64 APPLETODO_CERT_PASSWORD APPLETODO_APP_PROFILE_BASE64 APPLETODO_LIVE_PROFILE_BASE64

archive="$RUNNER_TEMP/AppleTodo.xcarchive"
xcodebuild -project AppleTodo.xcodeproj -scheme AppleTodo -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  "DEVELOPMENT_TEAM=$APPLETODO_TEAM_ID" "APPLETODO_BUNDLE_ID=$APPLETODO_BUNDLE_ID" \
  "APPLETODO_APP_PROFILE=$app_uuid" "APPLETODO_LIVE_PROFILE=$live_uuid" \
  CODE_SIGN_STYLE=Manual 'CODE_SIGN_IDENTITY=Apple Distribution' archive

xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$signing_dir/ExportOptions.plist" \
  -exportPath "$RUNNER_TEMP/apple-todo-ipa"
