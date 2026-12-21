#!/bin/bash
# Compila tutto in build/: GXFP5130.kext, SSDT-GXFP.aml, gxfp_fp (servizio), pam_gxfp.so, gxfp-agent,
# gli strumenti di gxfpmoc e gxfpctl. Prima: ./scarica-dipendenze.sh. Serve iasl (MaciASL) per l'SSDT.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"; B="$H/build"; mkdir -p "$B"
IASL=${IASL:-/Applications/MaciASL.app/Contents/MacOS/iasl-stable}
bash "$H/kext/build.sh"
"$IASL" -p "$B/SSDT-GXFP" "$H/acpi/SSDT-GXFP.dsl" >/dev/null
bash "$H/gxfpmoc/build-mac.sh"
bash "$H/match/build.sh"
xcrun clang -O2 -Wall -bundle -o "$B/pam_gxfp.so" "$H/pam/pam_gxfp.c" -lpam
xcrun clang -O2 -Wall -o "$B/gxfp-agent" "$H/agent/gxfp-agent.c" -framework ApplicationServices -framework CoreFoundation
xcrun clang -O2 -Wall -o "$B/gxfpctl" "$H/tools/gxfpctl.c" -framework IOKit -framework CoreFoundation
codesign -s - -f "$B/pam_gxfp.so"
codesign -s - -f -i local.gxfpd "$B/gxfp_fp"
codesign -s - -f -i local.gxfp-agent "$B/gxfp-agent"
echo "Tutto in $B"
