#!/bin/bash
# Genera una nuova chiave (PSK) del lettore GXFP5130 e la scrive nel sensore. Da lanciare con sudo.
# La chiave resta in /var/db/gxfp/psk_raw32.bin (root, 600). La copia della chiave di fabbrica è in psk-backup/.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "serve sudo"; exit 1; }
H="$(cd "$(dirname "$0")" && pwd)"
T="$H/build/gxfp_psk_tool"
D=/var/db/gxfp
[ -s "$H/psk-backup/bb010002-originale.bin" ] || { echo "manca la copia della chiave originale: mi fermo"; exit 1; }
[ ! -e "$D/psk_raw32.bin" ] || { echo "$D/psk_raw32.bin esiste già: mi fermo per non perderla"; exit 1; }

umask 077
mkdir -p "$D"; chmod 700 "$D"
"$T" --build-bb010002 "$D/bb010002-nuovo.bin" --out-psk-raw32 "$D/psk_raw32.bin"
chmod 600 "$D"/*
[ "$(stat -f %z "$D/psk_raw32.bin")" = 32 ] || { echo "chiave non valida"; exit 1; }
echo "--- scrittura nel sensore"
"$T" --upload-bb010002 "$D/bb010002-nuovo.bin"
echo "--- rilettura"
"$T" --dump-bb010002 "$D/bb010002-riletto.bin"
"$T" --dump-bb010003 "$D/bb010003-riletto.bin"
chmod 600 "$D"/*
ls -l "$D"
if cmp -s "$D/bb010002-riletto.bin" "$H/psk-backup/bb010002-originale.bin"; then
  echo "ATTENZIONE: il blocco riletto è ancora quello di fabbrica"
else
  echo "il blocco nel sensore è cambiato"
fi
cmp -s "$D/bb010002-riletto.bin" "$D/bb010002-nuovo.bin" && echo "il blocco riletto coincide con quello scritto" || echo "il blocco riletto è diverso da quello scritto (da controllare)"
