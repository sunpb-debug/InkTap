#!/bin/sh
set -eu
cd "$(dirname "$0")"
APP="build/InkTap.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -swift-version 5 -O Sensor.swift Tracking.swift Ink.swift Actions.swift Pictures.swift Region.swift RegionView.swift App.swift -o "$APP/Contents/MacOS/InkTap"
cp LICENSE "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.sunpb-debug.InkTap</string>
<key>CFBundleExecutable</key><string>InkTap</string>
<key>CFBundleName</key><string>InkTap</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.6.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
