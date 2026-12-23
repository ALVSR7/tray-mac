#!/bin/bash
# Exercise the one-time upgrade with an isolated accessory app, never the user's running Tray.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
export TRAY_INSTALL_DIR="$root/My Applications"
live="$TRAY_INSTALL_DIR/Tray.app"
new="$root/New/Tray.app"
marker="$TRAY_INSTALL_DIR/running"
cleanup() {
  if [[ -e "$marker" ]]; then
    read -r pid version < "$marker"
    if [[ "$(ps -p "$pid" -o comm= || true)" == "$live/Contents/MacOS/Tray" ]]; then kill -TERM "$pid"; fi
  fi
  rm -rf "$root"
}
trap cleanup EXIT
cat > "$root/Fixture.swift" <<'SWIFT'
import AppKit
@main struct Fixture {
  @MainActor static func main() throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let info = Bundle.main.infoDictionary!
    if info["FailLaunch"] != nil { exit(1) }
    let marker = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("running")
    let version = info["CFBundleShortVersionString"] as! String
    try "\(getpid()) \(version)\n".write(to: marker, atomically: true, encoding: .utf8)
    Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { _ in exit(0) }
    app.run()
  }
}
SWIFT
flags=(-target arm64-apple-macos26.0 -swift-version 5 -parse-as-library)
xcrun swiftc "${flags[@]}" -D UPDATE_TESTS Sources/UpdatePackage.swift Sources/UpdateInstall.swift \
  Installer/Upgrade.swift -o "$root/upgrade"
xcrun swiftc "${flags[@]}" "$root/Fixture.swift" -o "$root/fixture"
bundle() {
  mkdir -p "$1/Contents/MacOS"
  cp "$root/fixture" "$1/Contents/MacOS/Tray"
  cp Info.plist "$1/Contents/Info.plist"
  plutil -replace CFBundleIdentifier -string org.example.TrayUpdateFixture "$1/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$2" "$1/Contents/Info.plist"
  plutil -replace CFBundleShortVersionString -string "$3" "$1/Contents/Info.plist"
  if [[ "$4" == fail ]]; then plutil -insert FailLaunch -bool true "$1/Contents/Info.plist"; fi
  codesign --force --sign - "$1"
}
reject() { if "$root/upgrade" "$new"; then echo 'Unexpected success'; exit 1; fi; }
bundle "$new" 5 1.1 ok
reject
mkdir -p "$TRAY_INSTALL_DIR"
ln -s "$new" "$live"
reject
unlink "$live"
bundle "$live" 4 1.0 ok
open -n "$live"
for i in {1..50}; do if [[ -s "$marker" ]]; then break; fi; sleep .1; done
read -r first version < "$marker"
test "$version" = 1.0
echo broken >> "$new/Contents/Info.plist"
reject
kill -0 "$first"
bundle "$new" 5 1.1 fail
reject
read -r recovered version < "$marker"
test "$version" = 1.0
test "$recovered" != "$first"
kill -0 "$recovered"
echo 'PASS invalid input refused and launch failure restored the running original'
bundle "$new" 5 1.1 ok
"$root/upgrade" "$new"
read -r updated version < "$marker"
test "$version" = 1.1
test "$updated" != "$recovered"
kill -0 "$updated"
"$root/upgrade" "$new"
kill -0 "$updated"
backup=("$TRAY_INSTALL_DIR"/.tray-backup-*/Tray.app)
test "${#backup[@]}" = 1
test "$(plutil -extract CFBundleVersion raw "$backup/Contents/Info.plist")" = 4
codesign --verify --strict "$backup"
echo 'PASS quit, replace, relaunch, backup and repeated command'
