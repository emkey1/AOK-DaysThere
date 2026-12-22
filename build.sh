#!/bin/bash
# Builds WhereWasI.app next to this script. Pass "run" to open it afterwards.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product WhereWasI
APP=WhereWasI.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/WhereWasI" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.wherewasi.app</string>
<key>CFBundleName</key><string>Where Was I</string>
<key>CFBundleExecutable</key><string>WhereWasI</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPhotoLibraryUsageDescription</key><string>Reads the date and location of each photo to work out where you were each day. Photos are never changed or uploaded.</string>
</dict></plist>
P
# Icon/AppIcon.icon opens in Icon Composer, which comes with Xcode. Full paths, because
# actool's background helper can still be in the folder of an earlier build.
xcrun actool "$PWD/Icon/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist "$PWD/.build/icon.plist" >/dev/null
# A real certificate keeps the Photos permission across rebuilds; ad hoc signing works too.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
echo "Built $APP"
if [ "${1:-}" = run ]; then open "$APP"; fi
