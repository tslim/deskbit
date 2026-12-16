#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
app=.build/Deskbit.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Deskbit" "$app/Contents/MacOS/"
ditto "$bin/Deskbit_Deskbit.bundle" "$app/Contents/Resources/Deskbit_Deskbit.bundle"
plist="$app/Contents/Info.plist"
printf '{}' | plutil -convert xml1 -o "$plist" -- -
plutil -insert CFBundleExecutable -string Deskbit "$plist"
plutil -insert CFBundleName -string Deskbit "$plist"
plutil -insert CFBundleIdentifier -string com.tslim.deskbit "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleVersion -string 1 "$plist"
plutil -insert LSUIElement -bool YES "$plist"
plutil -insert NSBluetoothAlwaysUsageDescription -string "Deskbit uses Bluetooth to send your requested MiniToo clock and dashboard previews." "$plist"
codesign --force --sign - "$app"
codesign --verify "$app"
echo "Open with: open $app"
