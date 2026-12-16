#!/bin/zsh
# Builds "Hey Skydive.app" in this folder and runs the non-microphone tests. Does not launch the app.
set -euo pipefail
cd "${0:A:h}"

mkdir -p build
swiftc -Onone -swift-version 5 Sources/WakeDetector.swift Tests/main.swift -o build/tests
./build/tests

APP="Hey Skydive.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 Sources/*.swift -o "$APP/Contents/MacOS/HeySkydive"
codesign --force --sign - "$APP"   # ad-hoc signature so macOS privacy permissions stick to this bundle
codesign --verify --strict "$APP"
echo "Built $PWD/$APP"
