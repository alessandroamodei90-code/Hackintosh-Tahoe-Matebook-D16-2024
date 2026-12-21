#!/bin/zsh
# Fa usare a macOS la STESSA chiave del sensore che usa Windows, cosi' i due sistemi non se la riscrivono.
# Prima su Windows: estrai-chiave.ps1 (chiavetta "128", cartella Impronta-Windows) -> psk_windows.bin + Goodix_Cache.bin
#   sudo ./importa-chiave-windows.sh [cartella]      (default /Volumes/128/Impronta-Windows)
# Non scrive nel sensore: prova la chiave di Windows e, solo se funziona, la installa.
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}; D=/var/db/gxfp; S=${1:-/Volumes/128/Impronta-Windows}
P=$S/psk_windows.bin; C=$S/Goodix_Cache.bin; T=$(mktemp -d /var/db/gxfp/import.XXXX)
trap 'rm -rf $T' EXIT
[[ -f $P && $(stat -f %z $P) == 32 ]] || { echo "manca $P (32 byte): lancia prima estrai-chiave.ps1 su Windows"; exit 1; }
[[ -f $C && $(stat -f %z $C) -gt 8 ]] || { echo "manca $C"; exit 1; }
echo "controllo chiave (sha256, primi 4 byte): $(shasum -a 256 $P | cut -c1-8)"
launchctl bootout system /Library/LaunchDaemons/local.gxfpd.plist 2>/dev/null; sleep 1
$H/build/gxfp_info reset --reset-mcu >/dev/null 2>&1; sleep 1
echo "== prova TLS con la chiave di Windows (nessuna scrittura)"
$H/build/gxfp_capture --psk-raw32 $P --pov >$T/tls.txt 2>&1; rc=$?
tail -2 $T/tls.txt
if [[ $rc != 0 && $rc != 3 ]]; then
  $H/build/gxfp_info reset --reset-mcu >/dev/null 2>&1
  launchctl bootstrap system /Library/LaunchDaemons/local.gxfpd.plist
  echo "La chiave di Windows NON funziona col sensore (codice $rc): niente cambiato."
  echo "Probabilmente il sensore ha ancora la chiave di macOS: avvia Windows, usa l'impronta una volta, rilancia lo script."
  exit 1
fi
echo "== la chiave di Windows funziona: la installo"
[[ -f $D/psk_raw32-macos.bin ]] || cp -p $D/psk_raw32.bin $D/psk_raw32-macos.bin
[[ -f $D/bb010002-macos.bin ]] || cp -p $D/bb010002-nuovo.bin $D/bb010002-macos.bin
head -c $(( $(stat -f %z $C) - 8 )) $C > $T/sealed.bin; tail -c 8 $C > $T/seed8.bin
# blocco di ripristino uguale a quello di Windows: il servizio lo riscrive solo se il sensore perde la chiave
$H/build/gxfp_psk_tool --build-bb010002 $T/bb.bin --psk-raw32 $P --sealed-psk $T/sealed.bin --seed8 $T/seed8.bin >/dev/null 2>&1 \
  || { echo "costruzione blocco non riuscita: niente cambiato"; launchctl bootstrap system /Library/LaunchDaemons/local.gxfpd.plist; exit 1; }
install -m 600 $P $D/psk_raw32.bin
install -m 600 $T/bb.bin $D/bb010002-nuovo.bin
cp -p $C $D/goodix_cache-windows.bin; chmod 600 $D/*.bin
rm -P $P 2>/dev/null || rm -f $P
echo "chiave di Windows installata; psk_windows.bin cancellata dalla chiavetta"
echo "(la chiave di macOS resta in $D/psk_raw32-macos.bin per tornare indietro)"
rm -f $D/non-riscrivere
launchctl bootstrap system /Library/LaunchDaemons/local.gxfpd.plist; echo "servizio riavviato. Prova: sudo -k && sudo true"
