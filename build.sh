#!/bin/zsh
# Builds build/FanDial.app.
set -euo pipefail
cd "${0:A:h}"

swift build -c release
BIN=$(swift build -c release --show-bin-path)
APP=build/FanDial.app

rm -rf "$APP"
mkdir -p "$APP/Contents/"{MacOS,Helpers,Resources}
cp "$BIN/FanDial" "$APP/Contents/MacOS/"
cp "$BIN/fandiald" "$APP/Contents/Helpers/"
cp Support/Info.plist "$APP/Contents/"
cp Support/helper.sh Support/AppIcon.icns "$APP/Contents/Resources/"

codesign --force --sign - --options runtime --identifier local.fandial.helper "$APP/Contents/Helpers/fandiald"
codesign --force --sign - --options runtime "$APP"
echo "Built $PWD/$APP"
