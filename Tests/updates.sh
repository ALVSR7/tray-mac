#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=$(mktemp -d)
trap 'rm -rf "$dest"' EXIT
xcrun swiftc -target arm64-apple-macos26.0 -swift-version 5 -parse-as-library -D TESTS -D UPDATE_TESTS \
  Sources/*.swift Tests/Updates.swift -o "$dest/check"
"$dest/check" "$@"
