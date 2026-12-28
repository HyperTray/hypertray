#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(cat VERSION)}"
NOTES_SOURCE="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must use major.minor.patch." >&2; exit 1; }
[[ "$VERSION" == "$(cat VERSION)" ]] || { echo "VERSION file must match the release version ($VERSION)." >&2; exit 1; }
[[ -n "$NOTES_SOURCE" && -f "$NOTES_SOURCE" ]] || { echo "Pass a release-notes Markdown file as the second argument." >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit or discard all working-tree changes before preparing a release." >&2; exit 1; }
[[ -n "${HYPERTRAY_SIGN_IDENTITY:-}" ]] || { echo "Set HYPERTRAY_SIGN_IDENTITY to a Developer ID Application identity." >&2; exit 1; }
[[ -n "${HYPERTRAY_NOTARY_PROFILE:-}" ]] || { echo "Set HYPERTRAY_NOTARY_PROFILE to a notarytool Keychain profile." >&2; exit 1; }

SPARKLE_KEY="${HYPERTRAY_SPARKLE_KEY:-}"
unset HYPERTRAY_SPARKLE_KEY
NOTARY_OPTIONS=(--keychain-profile "$HYPERTRAY_NOTARY_PROFILE")
if [[ -n "${HYPERTRAY_NOTARY_KEYCHAIN:-}" ]]; then
  NOTARY_OPTIONS+=(--keychain "$HYPERTRAY_NOTARY_KEYCHAIN")
fi

DRAFT_OPTIONS=(--draft)
if [[ "${HYPERTRAY_PUBLISH:-false}" == "true" ]]; then
  [[ "$(gh repo view --json visibility --jq .visibility)" == "PUBLIC" ]] || { echo "Make the repository public before publishing a release for Sparkle."; exit 1; }
  DRAFT_OPTIONS=(--latest)
fi

RELEASE_TAG="v$VERSION"
if gh release view "$RELEASE_TAG" >/dev/null 2>&1; then
  echo "A GitHub release already exists for $RELEASE_TAG." >&2
  exit 1
fi

BUILD_VERSION="$(git rev-list --count HEAD)"
HYPERTRAY_VERSION="$VERSION" \
HYPERTRAY_BUILD_VERSION="$BUILD_VERSION" \
HYPERTRAY_DISTRIBUTION=1 \
./scripts/build-app.sh

APP="$PWD/.build-app/HyperTray.app"
TEMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/hypertray-release.XXXXXX")"
trap 'rm -rf "$TEMP_ROOT"' EXIT
NOTARY_ARCHIVE="$TEMP_ROOT/HyperTray-notarization.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$NOTARY_ARCHIVE"
NOTARY_RESULT="$TEMP_ROOT/notary-result.plist"
xcrun notarytool submit "$NOTARY_ARCHIVE" --wait --timeout 30m "${NOTARY_OPTIONS[@]}" --output-format plist > "$NOTARY_RESULT"
NOTARY_ID="$(plutil -extract id raw -o - "$NOTARY_RESULT")"
NOTARY_STATUS="$(plutil -extract status raw -o - "$NOTARY_RESULT")"
echo "Apple notarization: $NOTARY_STATUS ($NOTARY_ID)"
if [[ "$NOTARY_STATUS" != "Accepted" ]]; then
  xcrun notarytool log "$NOTARY_ID" "${NOTARY_OPTIONS[@]}" >&2
  exit 1
fi
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
codesign --verify --deep --strict "$APP"

RELEASE_DIR="$TEMP_ROOT/release"
mkdir -p "$RELEASE_DIR"
ARCHIVE_NAME="HyperTray-$VERSION.zip"
NOTES_NAME="HyperTray-$VERSION.md"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$RELEASE_DIR/$ARCHIVE_NAME"
cp "$NOTES_SOURCE" "$RELEASE_DIR/$NOTES_NAME"
DOWNLOAD_PREFIX="https://github.com/HyperTray/hypertray/releases/download/$RELEASE_TAG/"
SPARKLE_TOOLS="$PWD/.build/artifacts/sparkle/Sparkle/bin"
APPCAST_ARGS=(
  --download-url-prefix "$DOWNLOAD_PREFIX"
  --release-notes-url-prefix "$DOWNLOAD_PREFIX"
  --link "https://hypertray.app/"
  "$RELEASE_DIR"
)
if [[ -n "$SPARKLE_KEY" ]]; then
  printf '%s' "$SPARKLE_KEY" | "$SPARKLE_TOOLS/generate_appcast" --ed-key-file - "${APPCAST_ARGS[@]}"
else
  "$SPARKLE_TOOLS/generate_appcast" "${APPCAST_ARGS[@]}"
fi
unset SPARKLE_KEY
grep -q 'sparkle:edSignature=' "$RELEASE_DIR/appcast.xml"

# Build outside the appcast directory so Sparkle keeps using the ZIP.
DMG="$TEMP_ROOT/HyperTray-$VERSION.dmg"
./scripts/build-dmg.sh "$APP" "$DMG"
xcrun notarytool submit "$DMG" --wait --timeout 30m "${NOTARY_OPTIONS[@]}" --output-format plist > "$NOTARY_RESULT"
[[ "$(plutil -extract status raw -o - "$NOTARY_RESULT")" == Accepted ]] || { cat "$NOTARY_RESULT" >&2; exit 1; }
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
codesign --verify --strict "$DMG"

gh release create "$RELEASE_TAG" \
  --target "$(git rev-parse HEAD)" \
  --title "HyperTray $VERSION" \
  --notes-file "$NOTES_SOURCE" \
  "${DRAFT_OPTIONS[@]}" \
  "$RELEASE_DIR/$ARCHIVE_NAME" \
  "$RELEASE_DIR/$NOTES_NAME" \
  "$DMG" \
  "$RELEASE_DIR/appcast.xml"
