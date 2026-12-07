#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="build/VO Recorder.app"
WORK="build/work"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
ZIP="build/VO-Recorder-$VERSION.zip"
rm -rf "$APP" "$WORK" "$ZIP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK/AppIcon.iconset"

for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macos14.0" \
        -o "$WORK/VORecorder-$arch" Sources/*.swift
done
lipo -create "$WORK/VORecorder-arm64" "$WORK/VORecorder-x86_64" -output "$APP/Contents/MacOS/VORecorder"

swiftc -O -o "$WORK/make_icon" tools/make_icon.swift
"$WORK/make_icon" "$WORK/icon_1024.png"
for size in 16 32 128 256 512; do
    sips -z $size $size "$WORK/icon_1024.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double "$WORK/icon_1024.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

cp Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
# A real identity keeps the microphone permission across rebuilds; ad-hoc signing would ask again each time.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
codesign --force --sign "${IDENTITY:--}" "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Built $APP and $ZIP"
