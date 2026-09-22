#!/bin/bash
# Builds build/WinSnap.app. Signing with a stable identity (not ad-hoc) keeps the Accessibility grant across rebuilds.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/WinSnap.app
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS"
cp .build/release/WinSnap "$APP/Contents/MacOS/"
mkdir -p "$APP/Contents/Resources" && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.supremolabs.winsnap</string>
  <key>CFBundleName</key><string>WinSnap</string>
  <key>CFBundleExecutable</key><string>WinSnap</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
</dict></plist>
PLIST
# SIGN_ID overrides; else the first Apple Development cert; else ad-hoc (the grant then resets on every rebuild).
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | grep -m1 -o '"Apple Development[^"]*"' | tr -d '"' || true)}"
codesign --force --sign "${SIGN_ID:--}" "$APP"
echo "Built $APP"

# ./build.sh install: copy into /Applications and relaunch from there (needed for a reliable login item).
if [[ "${1:-}" == "install" ]]; then
    pkill -x WinSnap || true
    rm -rf /Applications/WinSnap.app
    cp -R "$APP" /Applications/
    open /Applications/WinSnap.app
    echo "Installed /Applications/WinSnap.app"
fi
