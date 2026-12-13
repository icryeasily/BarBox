#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Instala las herramientas de línea de comandos de Apple y vuelve a abrir este archivo."
    exit 1
fi
sdk_version=$(xcrun --sdk macosx --show-sdk-version | cut -d. -f1)
if [[ "$sdk_version" -lt 26 ]]; then
    echo "Se necesita el SDK macOS 26 o posterior. Actualiza las herramientas de Apple."
    exit 1
fi
mkdir -p build
cache="${BARBOX_CACHE:-$PWD/build/ModuleCache}"
work=$(mktemp -d "${TMPDIR:-/tmp}/barbox-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
product="BarBox"
flags=(-D BOX_STANDARD)
if [[ "${BARBOX_MENUS:-0}" == 1 ]]; then
    product="BarBox-Menus"
    flags=(-D MENU_ACCESS)
fi
app="$work/$product.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$cache"
export CLANG_MODULE_CACHE_PATH="$cache"
cp -X Support/Info.plist "$contents/Info.plist"
if [[ "$product" == "BarBox-Menus" ]]; then
    plutil -replace CFBundleIdentifier -string dev.icryeasily.BarBoxMenus "$contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "BarBox Menús" "$contents/Info.plist"
    plutil -replace CFBundleName -string "BarBox Menus" "$contents/Info.plist"
fi
cp -RX Resources/*.lproj "$contents/Resources/"
echo "BarBox  •  Preparando el icono"
xcrun swiftc -module-cache-path "$cache" Support/Icon.swift -o "$work/IconBuilder"
"$work/IconBuilder" "$work/BarBox.iconset" "$contents/Resources/BarBox.icns"
arches=()
for arch in ${BARBOX_ARCHS:-$(uname -m)}; do
    echo "BarBox  •  Compilando para $arch"
    xcrun swiftc "${flags[@]}" -swift-version 5 -parse-as-library -O -whole-module-optimization -module-cache-path "$cache" \
      -target "$arch-apple-macosx13.0" -module-name BarBox Sources/*.swift \
      -framework AppKit -framework Carbon -framework Quartz -framework ServiceManagement \
      -framework QuickLookThumbnailing -framework SwiftUI -framework UniformTypeIdentifiers \
      -o "$work/BarBox-$arch"
    arches+=("$work/BarBox-$arch")
done
if [[ ${#arches[@]} == 1 ]]; then
    cp -X "${arches[0]}" "$contents/MacOS/BarBox"
else
    xcrun lipo -create "${arches[@]}" -output "$contents/MacOS/BarBox"
fi
chmod +x "$contents/MacOS/BarBox"
plutil -lint "$contents/Info.plist" "$contents/Resources/"*.lproj/Localizable.strings >/dev/null
if [[ "$product" == "BarBox-Menus" ]]; then
    codesign --force --sign - --timestamp=none --options runtime "$app"
else
    codesign --force --sign - --timestamp=none --entitlements Support/BarBox.entitlements "$app"
fi
codesign --verify --strict --deep --verbose=2 "$app"
ditto -c -k --norsrc --keepParent "$app" "$PWD/build/$product-macOS.zip"
if [[ -e "$PWD/build/$product.app" ]]; then
    mv "$PWD/build/$product.app" "$work/previous.app"
fi
mv "$app" "$PWD/build/"
echo "BarBox  •  App preparada en $PWD/build/$product.app"
if [[ "${1:-}" != "--no-open" ]]; then open -R "$PWD/build/$product.app"; fi
