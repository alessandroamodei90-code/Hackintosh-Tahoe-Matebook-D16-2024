#!/bin/bash
# Mette GXFP5130.kext + SSDT-GXFP.aml (solo lettura, senza -gxfpwrite) sulla chiavetta TAHOE per la prova.
# Fa prima una copia di config.plist. Non tocca la EFI interna.
# Annulla: bash prova-chiavetta.sh --annulla
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
U=/Volumes/TAHOE/EFI/OC
K="$H/build/GXFP5130.kext"
BK="$H/chiavetta-config-prima-GXFP5130.plist"
[ -f "$U/config.plist" ] || { echo "Chiavetta TAHOE non montata: monta la sua partizione EFI."; exit 1; }

if [ "${1:-}" = "--annulla" ]; then
  [ -f "$BK" ] || { echo "nessuna copia da ripristinare"; exit 1; }
  cp -X "$BK" "$U/config.plist"; rm -rf "$U/Kexts/GXFP5130.kext" "$U/ACPI/SSDT-GXFP.aml"; sync
  echo "Chiavetta ripristinata."; exit 0
fi

bash "$H/kext/build.sh" >/dev/null
/Applications/MaciASL.app/Contents/MacOS/iasl-stable -p "$H/build/SSDT-GXFP" "$H/acpi/SSDT-GXFP.dsl" >/dev/null
COPYFILE_DISABLE=1 cp -X "$H/build/SSDT-GXFP.aml" "$U/ACPI/SSDT-GXFP.aml"
[ -f "$BK" ] || cp -X "$U/config.plist" "$BK"
rm -rf "$U/Kexts/GXFP5130.kext"
COPYFILE_DISABLE=1 cp -RX "$K" "$U/Kexts/"
find "$U" -name '._*' -delete

P=/usr/libexec/PlistBuddy
if ! $P -c "Print :Kernel:Add" "$U/config.plist" | grep -q 'GXFP5130.kext'; then
  n=$($P -c "Print :Kernel:Add" "$U/config.plist" | grep -c 'BundlePath')
  $P -c "Add :Kernel:Add:$n dict" \
     -c "Add :Kernel:Add:$n:Arch string x86_64" \
     -c "Add :Kernel:Add:$n:BundlePath string GXFP5130.kext" \
     -c "Add :Kernel:Add:$n:Comment string Lettore impronte GXFP5130 (prova, sola lettura)" \
     -c "Add :Kernel:Add:$n:Enabled bool true" \
     -c "Add :Kernel:Add:$n:ExecutablePath string Contents/MacOS/GXFP5130" \
     -c "Add :Kernel:Add:$n:MaxKernel string" \
     -c "Add :Kernel:Add:$n:MinKernel string 25.0.0" \
     -c "Add :Kernel:Add:$n:PlistPath string Contents/Info.plist" \
     "$U/config.plist"
fi
if ! $P -c "Print :ACPI:Add" "$U/config.plist" | grep -q 'SSDT-GXFP.aml'; then
  n=$($P -c "Print :ACPI:Add" "$U/config.plist" | grep -c 'Path =')
  $P -c "Add :ACPI:Add:$n dict" \
     -c "Add :ACPI:Add:$n:Comment string Metodi GPIO del lettore impronte per GXFP5130.kext" \
     -c "Add :ACPI:Add:$n:Enabled bool true" \
     -c "Add :ACPI:Add:$n:Path string SSDT-GXFP.aml" \
     "$U/config.plist"
fi
plutil -lint "$U/config.plist"
sync
diff <($P -c "Print :Kernel:Add" "$BK"; $P -c "Print :ACPI:Add" "$BK") <($P -c "Print :Kernel:Add" "$U/config.plist"; $P -c "Print :ACPI:Add" "$U/config.plist") || true
echo "Pronto. boot-args sulla chiavetta:"; $P -c "Print :NVRAM:Add:7C436110-AB2A-4BBB-A880-FE41995C9F82:boot-args" "$U/config.plist"
