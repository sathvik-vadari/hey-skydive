#!/bin/zsh
# Runs the non-microphone tests and builds into build/staging/ so a running copy is never overwritten.
# Does not launch anything.
set -euo pipefail
cd "${0:A:h}"

mkdir -p build
swiftc -Onone -swift-version 5 Sources/WakeDetector.swift Sources/TalkControl.swift Sources/StartPlan.swift Sources/Indicator.swift Tests/main.swift -o build/tests
./build/tests

# App icon, drawn from source each build (CoreGraphics + iconutil, both built in)
swiftc -O Icon/make-icon.swift -o build/make-icon
rm -rf build/AppIcon.iconset
./build/make-icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns

APP="build/staging/Hey Skydive.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
swiftc -O -swift-version 5 Sources/*.swift -o "$APP/Contents/MacOS/HeySkydive"
codesign --force --sign - "$APP"   # ad-hoc signature so macOS privacy permissions stick to this bundle
codesign --verify --strict "$APP"
echo "Built $PWD/$APP"
