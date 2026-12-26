#!/bin/bash
# Uso:  ./build.sh          compila e installa in /Applications (una sola copia)
#       ./build.sh in <cartella>  compila in quella cartella, senza installare
#       ./build.sh prove    compila ed esegue le prove con un telefono simulato
#       ./build.sh telefono compila ed esegue le prove con il telefono collegato (usa una cartella di prova)
#       ./build.sh demo     crea build/Trasferimento file Android Demo.app, con un telefono simulato
# Bastano gli Xcode Command Line Tools; con Xcode completo ci sono anche l'icona a livelli e le azioni per Comandi Rapidi.
set -euo pipefail
cd "$(dirname "$0")"
NOME="Trasferimento file Android"; ID="local.ponte.trasferimento"; VERSIONE="1.2"; MINIMO="14.0"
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
X="$(xcode-select -p)"; COMPLETO=""; xcrun -f actool >/dev/null 2>&1 && xcrun -f appintentsmetadataprocessor >/dev/null 2>&1 && COMPLETO=1
CHIAVEICONA=""
if [ -n "$COMPLETO" ]; then      # icona a livelli di macOS 26
  xcrun actool "$PWD/Icona.icon" --compile "$APP/Contents/Resources" --app-icon Icona --platform macosx \
    --minimum-deployment-target 14.0 --output-partial-info-plist "$LAVORO/icona.plist" --errors --warnings --output-format human-readable-text
  [ -f "$APP/Contents/Resources/Assets.car" ] || { echo "actool non ha creato Assets.car" >&2; exit 1; }
  CHIAVEICONA="<key>CFBundleIconName</key><string>Icona</string>"
fi
echo '["AppIntent","AppEnum","AppEntity","EntityQuery","TransientEntity","DynamicOptionsProvider","AppShortcutsProvider","AppShortcutProviding","AnyResolverProviding","AppIntentsPackage"]' > "$LAVORO/protocolli.json"
COSTANTI=(-wmo -module-name Trasferimento -emit-const-values-path "$LAVORO/app.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend "$LAVORO/protocolli.json")
"${SWIFT[@]}" "${COSTANTI[@]}" -parse-as-library "${FILE[@]}" "${LIB[@]}" -o "$APP/Contents/MacOS/$NOME"
if [ -n "$COMPLETO" ]; then      # elenco delle azioni per Comandi Rapidi
  printf '%s\n' "${FILE[@]}" | sed "s|^|$PWD/|" > "$LAVORO/sorgenti.txt"; echo "$LAVORO/app.swiftconstvalues" > "$LAVORO/valori.txt"
  xcrun appintentsmetadataprocessor --output "$APP/Contents/Resources" --toolchain-dir "$X/Toolchains/XcodeDefault.xctoolchain" \
    --module-name Trasferimento --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build/{print $3}')" \
    --platform-family macOS --deployment-target 14.0 --target-triple "$(uname -m)-apple-macos14.0" --source-file-list "$LAVORO/sorgenti.txt" \
    --swift-const-vals-list "$LAVORO/valori.txt" --no-app-shortcuts-localization --force
  [ -d "$APP/Contents/Resources/Metadata.appintents" ] || { echo "mancano i dati per Comandi Rapidi" >&2; exit 1; }
fi

if [ ! -f "$APP/Contents/Resources/Icona.icns" ]; then      # icona piatta per i sistemi precedenti
  swiftc -swift-version 5 Strumenti/icona.swift -o "$LAVORO/icona"
  "$LAVORO/icona" "$LAVORO/Icona.iconset"
  iconutil -c icns "$LAVORO/Icona.iconset" -o "$APP/Contents/Resources/Icona.icns"
fi

cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NOME</string>
<key>CFBundleDisplayName</key><string>$NOME</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>$NOME</string>
<key>CFBundleIconFile</key><string>Icona</string>$CHIAVEICONA
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSIONE</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>CFBundleLocalizations</key><array><string>it</string></array>
<key>LSMinimumSystemVersion</key><string>$MINIMO</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
xattr -cr "$APP"
# Comandi Rapidi esegue le azioni solo se la firma ha un Team ID: basta il certificato gratuito "Apple Development"
# (Xcode > Settings > Accounts). Senza, l'app funziona ma le azioni no. Per una copia da condividere: SIGN_IDENTITY=-
FIRMA="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development/{print $2; exit}')}"
[ -n "$FIRMA" ] || echo "nota: nessun certificato Apple Development, firma locale: le azioni di Comandi Rapidi non funzioneranno"
codesign --force -s "${FIRMA:--}" "$APP"
codesign --verify --strict "$APP"
case "$MODO" in demo) DOVE=build;; in) DOVE="${2:?manca la cartella}"; mkdir -p "$DOVE";; *) DOVE=/Applications;; esac
rm -rf "$DOVE/$NOME.app"
ditto "$APP" "$DOVE/$NOME.app"
echo "Creata: $DOVE/$NOME.app"
