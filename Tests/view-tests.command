#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d "${TMPDIR:-/tmp}/barbox-view-tests.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
cache="${BARBOX_CACHE:-$PWD/build/ModuleCache}"
mkdir -p "$cache"
export CLANG_MODULE_CACHE_PATH="$cache"
cp -RX Sources "$temp/"
sed -i '' '/^@main$/d' "$temp/Sources/Main.swift"
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$cache" \
  -target "$(uname -m)-apple-macosx13.0" "$temp"/Sources/*.swift Tests/ViewTests.swift -o "$temp/BarBoxViewsTest"
"$temp/BarBoxViewsTest"
