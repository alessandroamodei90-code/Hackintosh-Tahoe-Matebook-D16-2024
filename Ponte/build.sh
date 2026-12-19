#!/bin/bash
# Uso:  ./build.sh          crea build/Trasferimento file Android.app
#       ./build.sh prove    compila ed esegue le prove con un telefono simulato
#       ./build.sh telefono compila ed esegue le prove con il telefono collegato (usa una cartella di prova)
#       ./build.sh demo     crea build/Trasferimento file Android Demo.app, con un telefono simulato
set -euo pipefail
cd "$(dirname "$0")"
NOME="Trasferimento file Android"; ID="local.ponte.trasferimento"; VERSIONE="1.0"; MINIMO="14.0"
MODO="${1:-app}"
mkdir -p build
LAVORO="$(mktemp -d)"; trap 'rm -rf "$LAVORO"' EXIT
SWIFT=(swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx$MINIMO" -import-objc-header Sorgenti/USB/ausb.h)
LIB=("$LAVORO/ausb.o" -framework IOKit -framework CoreFoundation)
clang -c -O2 -Wall -mmacosx-version-min="$MINIMO" Sorgenti/USB/ausb.c -o "$LAVORO/ausb.o"

if [[ "$MODO" == prove || "$MODO" == telefono ]]; then
    "${SWIFT[@]}" Sorgenti/Motore/*.swift Sorgenti/Demo/TelefonoFinto.swift Prove/main.swift "${LIB[@]}" -o build/prove
    exec build/prove $([[ "$MODO" == telefono ]] && echo telefono)
fi

FILE=(Sorgenti/Motore/*.swift Sorgenti/Interfaccia/*.swift)
if [[ "$MODO" == demo ]]; then
    NOME="$NOME Demo"; ID="$ID.demo"; FILE+=(Sorgenti/Demo/*.swift); SWIFT+=(-D DEMO)
fi
APP="$LAVORO/$NOME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
"${SWIFT[@]}" -parse-as-library "${FILE[@]}" "${LIB[@]}" -o "$APP/Contents/MacOS/$NOME"

swiftc -swift-version 5 Strumenti/icona.swift -o "$LAVORO/icona"
"$LAVORO/icona" "$LAVORO/Icona.iconset"
iconutil -c icns "$LAVORO/Icona.iconset" -o "$APP/Contents/Resources/Icona.icns"

cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NOME</string>
<key>CFBundleDisplayName</key><string>$NOME</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>$NOME</string>
<key>CFBundleIconFile</key><string>Icona</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSIONE</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>CFBundleLocalizations</key><array><string>it</string></array>
<key>LSMinimumSystemVersion</key><string>$MINIMO</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
xattr -cr "$APP"
codesign --force -s - "$APP"
codesign --verify --strict "$APP"
rm -rf "build/$NOME.app"
ditto "$APP" "build/$NOME.app"
echo "Creata: build/$NOME.app"
