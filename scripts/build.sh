#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/codecs.sh
swift build -c release
bin=$(swift build -c release --show-bin-path)
app=.build/Deskbit.app
rm -rf "$app/Contents/Resources/Deskbit_Deskbit.bundle" "$app/Contents/PlugIns/DeskbitWidget.appex"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
exe="$app/Contents/MacOS/Deskbit"
cp "$bin/Deskbit" "$exe"
bundle_codec() {
    local name=$1 source lib="$app/Contents/Frameworks/$1.dylib"
    source=$(otool -L "$exe" | awk -v name="$name" '
        $0 ~ ("/" name "[.].*dylib ") { sub(/^[[:space:]]+/, ""); sub(/ [(]compatibility version .*/, ""); print }')
    test -f "$source"
    install -m 755 "$source" "$lib"
    install_name_tool -id "@loader_path/$name.dylib" "$lib"
    install_name_tool -change "$source" "@executable_path/../Frameworks/$name.dylib" "$exe"
    codesign --force --sign - "$lib"
}
bundle_codec liblzo2
bundle_codec libzstd
cp "$lzo_prefix/COPYING" "$app/Contents/Resources/LZO-COPYING"
cp "$zstd_prefix/LICENSE" "$app/Contents/Resources/Zstd-LICENSE"
ditto "$bin/Deskbit_Deskbit.bundle" "$app/Contents/Resources/Deskbit_Deskbit.bundle"
plist="$app/Contents/Info.plist"
printf '{}' | plutil -convert xml1 -o "$plist" -- -
plutil -insert CFBundleExecutable -string Deskbit "$plist"
plutil -insert CFBundleName -string Deskbit "$plist"
plutil -insert CFBundleIdentifier -string com.tslim.deskbit "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleVersion -string 4 "$plist"
plutil -insert CFBundleShortVersionString -string 1.0 "$plist"
plutil -insert LSUIElement -bool YES "$plist"
plutil -insert NSBluetoothAlwaysUsageDescription -string "Deskbit uses Bluetooth to find your MiniToo and send the live dashboard and sleep landscape." "$plist"
scripts/build-widget.sh "$app"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Open with: open $app"
