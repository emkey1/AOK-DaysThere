#!/bin/bash
# Builds AOK-DaysThere.app next to this script. Pass "run" to open it afterwards.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product WhereWasI
APP=AOK-DaysThere.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/WhereWasI" "$APP/Contents/MacOS/AOK-DaysThere"
cp Config/Info.plist "$APP/Contents/"
cp Config/container-migration.plist "$APP/Contents/Resources/"
# Icon/AppIcon.icon opens in Icon Composer, which comes with Xcode. Full paths, because
# actool's background helper can still be in the folder of an earlier build.
xcrun actool "$PWD/Icon/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist "$PWD/.build/icon.plist" >/dev/null
# A real certificate keeps the Photos permission across rebuilds; ad hoc signing works too.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --options runtime --entitlements Config/AOK-DaysThere.entitlements --sign "${ID:--}" "$APP"
echo "Built $APP"
if [ "${1:-}" = run ]; then open "$APP"; fi
