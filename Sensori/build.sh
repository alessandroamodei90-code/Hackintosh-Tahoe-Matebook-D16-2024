#!/bin/bash
# Compila Sensori.app. Serve solo Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
ARCH=$(uname -m); T="$ARCH-apple-macos13.0"; B=$(mktemp -d); trap 'rm -rf "$B"' EXIT
A=Sensori.app; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
# Icona stile macOS (rigenerabile con: swift Icona/crea-icona.swift Icona && iconutil -c icns Icona/Sensori.iconset -o Icona/Sensori.icns)
cp Icona/Sensori.icns "$A/Contents/Resources/Sensori.icns"
xcrun clang -O2 -Wall -target "$T" -c Sources/hw.c -o "$B/hw.o"
xcrun swiftc -O -swift-version 5 -target "$T" -import-objc-header Sources/hw.h Sources/*.swift "$B/hw.o" \
  -framework IOKit -framework CoreWLAN -o "$A/Contents/MacOS/Sensori"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.sensori</string>
<key>CFBundleName</key><string>Sensori</string>
<key>CFBundleExecutable</key><string>Sensori</string>
<key>CFBundleIconFile</key><string>Sensori</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.1</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleDevelopmentRegion</key><string>it</string>
</dict></plist>
P
codesign --force -s - "$A"
echo "Creata $PWD/$A"
