#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
cache="${BARBOX_CACHE:-$PWD/build/ModuleCache}"
export CLANG_MODULE_CACHE_PATH="$cache"
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$cache" \
  -target "$(uname -m)-apple-macosx13.0" Sources/Storage.swift Sources/Strings.swift Sources/Placement.swift Sources/ExtensionModel.swift Sources/BarLayout.swift \
  Tests/StorageTests.swift Tests/ExtensionTests.swift -o build/StorageTests
./build/StorageTests
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$cache" \
  -target "$(uname -m)-apple-macosx13.0" -typecheck Sources/*.swift
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$cache" \
  -target "$(uname -m)-apple-macosx13.0" -D MENU_ACCESS -typecheck Sources/*.swift
plutil -lint Support/Info.plist Support/BarBox.entitlements Resources/*/*.strings
