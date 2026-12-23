#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
build="${TRAY_BUILD_DIR:-$PWD/.build}"
app="$build/TrayWelcomeChecks.app"
mkdir -p "$build/cache" "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string local.TrayWelcomeChecks "$app/Contents/Info.plist"
cp -R Resources/Tour Resources/Tray.icns "$app/Contents/Resources/"
swiftc -target arm64-apple-macos26.0 -module-cache-path "$build/cache" -swift-version 5 -parse-as-library -D TESTS Sources/*.swift Tests/WelcomeChecks.swift -o "$app/Contents/MacOS/Tray"
codesign --force --sign - "$app"
for mode in shared sharedDenied sameName finder denied upgrade full later retry both partial capture drop escape interrupt; do
  "$app/Contents/MacOS/Tray" "$mode"
done
