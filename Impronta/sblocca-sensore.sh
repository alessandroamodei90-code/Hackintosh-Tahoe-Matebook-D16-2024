#!/bin/zsh
# Sblocca il sensore rimasto "locked" (sessione TLS bloccata) con la stessa procedura che il driver
# Linux di Metrohan usa a ogni errore: notify power, unlock TLS, reset MCU. Non scrive la chiave.
# Poi rilegge stato e chiave e prova la connessione TLS con la chiave di /var/db/gxfp.
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}; D=/var/db/gxfp; T=$(date +%H%M%S)
launchctl bootout system /Library/LaunchDaemons/local.gxfpd.plist 2>/dev/null; sleep 1
echo "== reset (unlock TLS + reset MCU)"; $H/build/gxfp_info reset --reset-mcu 2>&1 | tail -3
sleep 1
echo "== info"; $H/build/gxfp_info 2>&1 | grep -E 'chip id|firmware|failed|tls_connected|locked|tls_session'
echo "== chiave nel sensore"
$H/build/gxfp_psk_tool --dump-bb010002 $D/bb010002-avvio-$T.bin 2>&1 | tail -1
$H/build/gxfp_psk_tool --dump-bb010003 $D/bb010003-avvio-$T.bin 2>&1 | tail -1
for f in bb010002 bb010003; do
  n=$D/$f-avvio-$T.bin; [[ -f $n ]] || { echo "$f: nessuna lettura"; continue; }
  r="$f: $(stat -f %z $n) byte"
  cmp -s $n $D/$f-riletto.bin && r="$r, uguale alla rilettura di oggi"
  cmp -s $n $H/psk-backup/$f-originale.bin && r="$r, UGUALE ALL'ORIGINALE WINDOWS"
  echo $r
done
echo "== prova TLS"; $H/build/gxfp_capture --psk-raw32 $D/psk_raw32.bin --pov 2>&1 | tail -4; echo "codice uscita: ${pipestatus[1]} (0 o 3 = TLS ok)"
launchctl bootstrap system /Library/LaunchDaemons/local.gxfpd.plist; echo "servizio riavviato"
