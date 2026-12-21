#!/bin/zsh
# Riscrive nel sensore LA STESSA chiave di oggi (/var/db/gxfp/bb010002-nuovo.bin): nessuna chiave nuova,
# le impronte registrate restano valide. Prima sblocca il sensore, dopo prova la connessione TLS.
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}; D=/var/db/gxfp; T=$(date +%H%M%S)
[[ -s $D/bb010002-nuovo.bin && -s $D/psk_raw32.bin ]] || { echo "manca la chiave di oggi: mi fermo"; exit 1; }
launchctl bootout system /Library/LaunchDaemons/local.gxfpd.plist 2>/dev/null; sleep 1
$H/build/gxfp_info reset --reset-mcu 2>&1 | tail -1; sleep 1
echo "== scrittura (stessa chiave)"; $H/build/gxfp_psk_tool --upload-bb010002 $D/bb010002-nuovo.bin 2>&1 | tail -2
$H/build/gxfp_psk_tool --dump-bb010002 $D/bb010002-dopo-riscrittura-$T.bin 2>&1 | tail -1
echo "BB010002 ora: $(stat -f %z $D/bb010002-dopo-riscrittura-$T.bin 2>/dev/null) byte"
echo "== prova TLS"; $H/build/gxfp_capture --psk-raw32 $D/psk_raw32.bin --pov 2>&1 | tail -3
echo "codice uscita: ${pipestatus[1]} (0 o 3 = TLS ok)"
chmod 600 $D/*.bin
launchctl bootstrap system /Library/LaunchDaemons/local.gxfpd.plist; echo "servizio riavviato"
