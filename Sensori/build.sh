#!/bin/bash
# Compila Sensori.app.
#   build.sh             compila e installa in /Applications (una sola copia)
#   build.sh <cartella>  compila in quella cartella, senza installare
# Bastano gli Xcode Command Line Tools; con Xcode completo ci sono anche l'icona a livelli e le azioni per Comandi Rapidi.
set -euo pipefail
cd "$(dirname "$0")"
ARCH=$(uname -m); T="$ARCH-apple-macos13.0"; B=$(mktemp -d); trap 'rm -rf "$B"' EXIT
A="$B/Sensori.app"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
X="$(xcode-select -p)"; COMPLETO=""; xcrun -f actool >/dev/null 2>&1 && xcrun -f appintentsmetadataprocessor >/dev/null 2>&1 && COMPLETO=1
CHIAVEICONA=""
if [ -n "$COMPLETO" ]; then      # icona a livelli di macOS 26
  xcrun actool "$PWD/Icona/Sensori.icon" --compile "$A/Contents/Resources" --app-icon Sensori --platform macosx \
    --minimum-deployment-target 13.0 --output-partial-info-plist "$B/icona.plist" --errors --warnings --output-format human-readable-text
  [ -f "$A/Contents/Resources/Assets.car" ] || { echo "actool non ha creato Assets.car" >&2; exit 1; }
  CHIAVEICONA="<key>CFBundleIconName</key><string>Sensori</string>"
fi
echo '["AppIntent","AppEnum","AppEntity","EntityQuery","TransientEntity","DynamicOptionsProvider","AppShortcutsProvider","AppShortcutProviding","AnyResolverProviding","AppIntentsPackage"]' > "$B/protocolli.json"
COSTANTI=(-wmo -module-name Sensori -emit-const-values-path "$B/app.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend "$B/protocolli.json")
# Icona piatta per i sistemi precedenti (rigenerabile con: swift Icona/crea-icona.swift Icona && iconutil -c icns Icona/Sensori.iconset -o Icona/Sensori.icns)
[ -f "$A/Contents/Resources/Sensori.icns" ] || cp Icona/Sensori.icns "$A/Contents/Resources/"
xcrun clang -O2 -Wall -target "$T" -c Sources/hw.c -o "$B/hw.o"
xcrun swiftc -O "${COSTANTI[@]}" -swift-version 5 -target "$T" -import-objc-header Sources/hw.h Sources/*.swift "$B/hw.o" \
  -framework IOKit -framework CoreWLAN -o "$A/Contents/MacOS/Sensori"
if [ -n "$COMPLETO" ]; then      # elenco delle azioni per Comandi Rapidi
  printf '%s\n' Sources/*.swift | sed "s|^|$PWD/|" > "$B/sorgenti.txt"; echo "$B/app.swiftconstvalues" > "$B/valori.txt"
  xcrun appintentsmetadataprocessor --output "$A/Contents/Resources" --toolchain-dir "$X/Toolchains/XcodeDefault.xctoolchain" \
    --module-name Sensori --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build/{print $3}')" \
    --platform-family macOS --deployment-target 13.0 --target-triple "$(uname -m)-apple-macos13.0" --source-file-list "$B/sorgenti.txt" \
    --swift-const-vals-list "$B/valori.txt" --no-app-shortcuts-localization --force
  [ -d "$A/Contents/Resources/Metadata.appintents" ] || { echo "mancano i dati per Comandi Rapidi" >&2; exit 1; }
fi
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.sensori</string>
<key>CFBundleName</key><string>Sensori</string>
<key>CFBundleExecutable</key><string>Sensori</string>
<key>CFBundleIconFile</key><string>Sensori</string>$CHIAVEICONA
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.8</string>
<key>CFBundleVersion</key><string>10</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleDevelopmentRegion</key><string>it</string>
</dict></plist>
P
# Comandi Rapidi esegue le azioni solo se la firma ha un Team ID: basta il certificato gratuito "Apple Development"
# (Xcode > Settings > Accounts). Senza, l'app funziona ma le azioni no. Per una copia da condividere: SIGN_IDENTITY=-
FIRMA="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development/{print $2; exit}')}"
[ -n "$FIRMA" ] || echo "nota: nessun certificato Apple Development, firma locale: le azioni di Comandi Rapidi non funzioneranno"
codesign --force -s "${FIRMA:--}" "$A"
if [ -n "${1:-}" ]; then mkdir -p "$1"; rm -rf "$1/Sensori.app"; mv "$A" "$1/"; echo "Creata $1/Sensori.app"; exit 0; fi
rm -rf "/Applications/Sensori.app"; mv "$A" "/Applications/Sensori.app"
echo "Installata /Applications/Sensori.app"
