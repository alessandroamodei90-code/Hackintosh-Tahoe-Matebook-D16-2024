#!/bin/bash
# Porta il lettore d'impronte sulla EFI INTERNA (disk0s1): GXFP5130.kext + SSDT-GXFP.aml + boot-arg -gxfpwrite.
# Copia di sicurezza di config.plist prima di ogni modifica. Usa gli stessi file gia' provati sulla chiavetta.
#   sudo bash efi-interna.sh            installa
#   sudo bash efi-interna.sh --annulla  ripristina config.plist e toglie kext e SSDT
# Se il Mac non si avviasse: avvia dalla chiavetta TAHOE e lancia --annulla.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "serve sudo"; exit 1; }
H="$(cd "$(dirname "$0")" && pwd)"
DEV=disk0s1
K="$H/build/GXFP5130.kext"
A="$H/build/SSDT-GXFP.aml"
BK="$H/efi-interna-config-prima-GXFP5130.plist"
P=/usr/libexec/PlistBuddy
BA=":NVRAM:Add:7C436110-AB2A-4BBB-A880-FE41995C9F82:boot-args"

diskutil info $DEV | grep -q 'Device Location: *Internal' || { echo "$DEV non e' interno: mi fermo"; exit 1; }
MP=$(diskutil info $DEV | sed -n 's/^ *Mount Point: *//p')
if [ -z "$MP" ]; then diskutil mount $DEV >/dev/null; MP=$(diskutil info $DEV | sed -n 's/^ *Mount Point: *//p'); fi
U="$MP/EFI/OC"
[ -f "$U/config.plist" ] || { echo "OpenCore non trovato su $DEV ($MP)"; exit 1; }
echo "EFI interna: $U"

if [ "${1:-}" = "--annulla" ]; then
  [ -f "$BK" ] || { echo "nessuna copia da ripristinare"; exit 1; }
  cp -X "$BK" "$U/config.plist"; rm -rf "$U/Kexts/GXFP5130.kext" "$U/ACPI/SSDT-GXFP.aml"; sync
  echo "EFI interna ripristinata. Riavvia."; exit 0
fi

[ -d "$K" ] && [ -f "$A" ] || { echo "manca build/GXFP5130.kext o build/SSDT-GXFP.aml"; exit 1; }
[ -f "$BK" ] || { cp -X "$U/config.plist" "$BK"; cp -X "$U/config.plist" "$U/config-prima-GXFP5130.plist"; }
echo "copia di sicurezza: $BK (e $U/config-prima-GXFP5130.plist)"

COPYFILE_DISABLE=1 cp -X "$A" "$U/ACPI/SSDT-GXFP.aml"
rm -rf "$U/Kexts/GXFP5130.kext"
COPYFILE_DISABLE=1 cp -RX "$K" "$U/Kexts/"
find "$U" -name '._*' -delete

if ! $P -c "Print :Kernel:Add" "$U/config.plist" | grep -q 'GXFP5130.kext'; then
  n=$($P -c "Print :Kernel:Add" "$U/config.plist" | grep -c 'BundlePath')
  $P -c "Add :Kernel:Add:$n dict" \
     -c "Add :Kernel:Add:$n:Arch string x86_64" \
     -c "Add :Kernel:Add:$n:BundlePath string GXFP5130.kext" \
     -c "Add :Kernel:Add:$n:Comment string Lettore impronte GXFP5130" \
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
cur=$($P -c "Print $BA" "$U/config.plist")
case " $cur " in *" -gxfpwrite "*) ;; *) $P -c "Set $BA $cur -gxfpwrite" "$U/config.plist" ;; esac
plutil -lint "$U/config.plist"
sync
echo "--- differenze rispetto a prima:"
diff <($P -c "Print :Kernel:Add" "$BK"; $P -c "Print :ACPI:Add" "$BK"; $P -c "Print $BA" "$BK") \
     <($P -c "Print :Kernel:Add" "$U/config.plist"; $P -c "Print :ACPI:Add" "$U/config.plist"; $P -c "Print $BA" "$U/config.plist") || true
echo "--- NVRAM Delete contiene boot-args?"; $P -c "Print :NVRAM:Delete:7C436110-AB2A-4BBB-A880-FE41995C9F82" "$U/config.plist" | grep -q boot-args && echo si || echo "NO (attenzione)"
echo "Fatto. Spegni, togli la chiavetta e avvia dal disco interno."
