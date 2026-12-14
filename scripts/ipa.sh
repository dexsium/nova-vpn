#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build="${1:?build number}"
version="$(awk '$1 == "MARKETING_VERSION:" {print $2}' ios/project.yml)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid MARKETING_VERSION"; exit 1; }
root="$PWD"
mkdir -p Builds
check="$(mktemp -d)"
swiftc ios/Shared/RouteStore.swift ios/App/RouteReportText.swift scripts/route-check.swift -o "$check/check-routes"
"$check/check-routes"
cd ios
swift ../scripts/icon.swift
xcodegen generate
xcodebuild -project NovaVPN.xcodeproj -scheme NovaVPN -configuration Release \
 -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$root/.cache/Derived" \
 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
 CODE_SIGN_IDENTITY="" CURRENT_PROJECT_VERSION="$build" MARKETING_VERSION="$version" \
 -quiet build
stage="$(mktemp -d)"
mkdir "$stage/Payload"
app="$stage/Payload/NovaVPN.app"
ditto "$root/.cache/Derived/Build/Products/Release-iphoneos/NovaVPN.app" "$app"
ext="$app/PlugIns/PacketTunnel.appex"
cmp App/Jeton.json "$app/Jeton.json"
python3 - "$app/Info.plist" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as source:
    info = plistlib.load(source)
key = "UISupportedInterfaceOrientations"
for field in [key] + [name for name in info if name.startswith(key + "~")]:
    if info.get(field) != ["UIInterfaceOrientationPortrait"]:
        sys.exit(f"Expected portrait only in {field}, got {info.get(field)!r}")
PY
mkdir -p "$app/Frameworks"
cp NovaVPN.entitlements "$app/"
cp PacketTunnel.entitlements "$ext/"
for binary in "$app/NovaVPN" "$ext/PacketTunnel"; do
 test "$(lipo -archs "$binary")" = arm64
 if codesign -d "$binary" 2>/dev/null; then echo "Unexpected signature"; exit 1; fi
 test "$(plutil -extract CFBundleVersion raw "$(dirname "$binary")/Info.plist")" = "$build"
 test "$(plutil -extract CFBundleShortVersionString raw "$(dirname "$binary")/Info.plist")" = "$version"
done
test "$(stat -f %z "$ext/PacketTunnel")" -gt 5000000
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$ext/Info.plist")" = com.apple.networkextension.packet-tunnel
cd "$stage"
file="$root/Builds/NovaVPN-v$version-b$(printf '%03d' "$build").ipa"
zip -qry "$file" Payload
unzip -tq "$file"
shasum -a 256 "$file"
