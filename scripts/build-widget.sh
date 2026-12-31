#!/bin/bash
set -euo pipefail
widget="${1:?Expected a Deskbit.app path}/Contents/PlugIns/DeskbitWidget.appex"
resources="$widget/Contents/Resources/Art"
mkdir -p "$widget/Contents/MacOS" "$resources"
swiftc -O -parse-as-library -application-extension -target "$(uname -m)-apple-macosx14.0" \
    Sources/Deskbit/{WidgetSnapshot,Readings,Kinabalu}.swift Widget/*.swift \
    -Xlinker -e -Xlinker _NSExtensionMain -o "$widget/Contents/MacOS/DeskbitWidget"
cp Widget/Info.plist "$widget/Contents/Info.plist"
cp Sources/Deskbit/Art/*-{sunrise,day,sunset,night}.png "$resources/"
ditto Widget/Fonts "$widget/Contents/Resources/Fonts"
cp Sources/Deskbit/Art/{agent-running,agent-waiting,agent-blocked,agent-failed,codex,claude,cursor}.png "$resources/"
codesign --force --sign - --entitlements Widget/DeskbitWidget.entitlements "$widget"
