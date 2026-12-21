#!/bin/bash
# Compila Impronta.app e la sposta in /Applications (una sola copia, come Sensori).
set -euo pipefail
cd "$(dirname "$0")"
ARCH=$(uname -m); T="$ARCH-apple-macos14.0"; B=$(mktemp -d); trap 'rm -rf "$B"' EXIT
A="$B/Impronta.app"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
# Icona: swift Icona/crea-icona.swift Icona && iconutil -c icns Icona/Impronta.iconset -o Icona/Impronta.icns
cp Icona/Impronta.icns "$A/Contents/Resources/Impronta.icns"
xcrun swiftc -O -swift-version 5 -target "$T" -parse-as-library Sources/*.swift \
  -framework IOKit -framework OpenDirectory -o "$A/Contents/MacOS/Impronta"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.impronta</string>
<key>CFBundleName</key><string>Impronta</string>
<key>CFBundleExecutable</key><string>Impronta</string>
<key>CFBundleIconFile</key><string>Impronta</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>NSAppleEventsUsageDescription</key><string>Serve per salvare la password di sblocco con i permessi di amministratore.</string>
</dict></plist>
P
codesign --force -s - "$A"
rm -rf /Applications/Impronta.app
mv "$A" /Applications/Impronta.app
echo "Installata /Applications/Impronta.app"
