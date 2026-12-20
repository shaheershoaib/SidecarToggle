#!/bin/bash
# Builds "Sidecar Toggle.app" (Apple silicon + Intel) and build/SidecarToggle.zip.
#   ./build.sh            build and zip
#   ./build.sh install    also put it in ~/Applications and open it
# Signing for distribution (optional):
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"  signs with your certificate
#   NOTARY_PROFILE=<name from `xcrun notarytool store-credentials`>  also notarizes and staples
# Without DEVELOPER_ID the app is ad-hoc signed: fine on your own Mac, but people who
# download it have to approve it once in System Settings > Privacy & Security.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Sidecar Toggle.app"
ZIP="build/SidecarToggle.zip"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
swiftc -O icon.swift -o build/icon
build/icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build/icon build/AppIcon.iconset
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13" main.swift -o "build/SidecarToggle-$arch"
done
lipo -create build/SidecarToggle-arm64 build/SidecarToggle-x86_64 -output "$APP/Contents/MacOS/SidecarToggle"
rm build/SidecarToggle-arm64 build/SidecarToggle-x86_64

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --options runtime --timestamp -s "$DEVELOPER_ID" "$APP"
else
  codesign --force -s - "$APP"
fi
ditto -c -k --keepParent "$APP" "$ZIP"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  ditto -c -k --keepParent "$APP" "$ZIP"
fi
echo "Built $APP and $ZIP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x SidecarToggle 2>/dev/null || true
  # Versions before 1.0.0 ran from a LaunchAgent; remove it so only the login item remains.
  launchctl bootout "gui/$(id -u)/local.sidecar-toggle" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/local.sidecar-toggle.plist"
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Sidecar Toggle.app"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/Sidecar Toggle.app"
  echo "Installed ~/Applications/Sidecar Toggle.app"
fi
