#!/bin/bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
app="${1:?Pass the absolute path to HyperTray.app}"
output="${2:?Pass the output DMG path}"
[[ "$(lipo -archs "$app/Contents/MacOS/HyperTray")" == arm64 ]] || exit 1
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swift "$scripts/dmg-background.swift" "$temp/background"
uvx dmgbuild==2.0.0 -s "$scripts/dmg.py" -Dapp="$app" -Dbackground="$temp/background.png" HyperTray "$output"
codesign --timestamp --sign "${HYPERTRAY_SIGN_IDENTITY:?}" "$output"
hdiutil verify "$output"
