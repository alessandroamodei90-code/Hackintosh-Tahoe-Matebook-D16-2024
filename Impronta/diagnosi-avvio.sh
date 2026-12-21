#!/bin/zsh
# Sola lettura: confronta la chiave nel sensore dopo l'accensione con quella scritta oggi.
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}; D=/var/db/gxfp; T=$(date +%H%M%S)
launchctl bootout system /Library/LaunchDaemons/local.gxfpd.plist 2>/dev/null
sleep 1
echo "== info"; $H/build/gxfp_info 2>&1 | head -25
echo "== BB010002"; $H/build/gxfp_psk_tool --dump-bb010002 $D/bb010002-avvio-$T.bin 2>&1 | tail -3
echo "== BB010003"; $H/build/gxfp_psk_tool --dump-bb010003 $D/bb010003-avvio-$T.bin 2>&1 | tail -3
for f in bb010002 bb010003; do
  n=$D/$f-avvio-$T.bin
  [[ -f $n ]] || { echo "$f: nessuna lettura"; continue; }
  echo "$f: $(stat -f %z $n) byte"
  cmp -s $n $D/$f-riletto.bin && echo "  = uguale alla rilettura di oggi pomeriggio" || echo "  ! DIVERSA dalla rilettura di oggi pomeriggio"
  cmp -s $n $H/psk-backup/$f-originale.bin && echo "  = uguale all'ORIGINALE di fabbrica/Windows"
done
launchctl bootstrap system /Library/LaunchDaemons/local.gxfpd.plist
echo "servizio riavviato"
