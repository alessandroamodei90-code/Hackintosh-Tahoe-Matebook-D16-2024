#!/bin/bash
# Controlla la chiave scritta da nuova-chiave.sh: confronta i blocchi riletti con quello scritto,
# poi apre una sessione TLS con il sensore (modalità POV di gxfp_capture: nessun dito, nessuna impronta).
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "serve sudo"; exit 1; }
H="$(cd "$(dirname "$0")" && pwd)"
D=/var/db/gxfp
hexpart() { xxd -p -s "$2" -l "$3" "$1" | tr -d '\n'; }

echo "--- blocchi"
# bb010002-nuovo.bin: [BB010002][len=8][seed8] [BB010003][len][wb: hmac32 + ...]
s_new=$(hexpart "$D/bb010002-nuovo.bin" 8 8);  s_rd=$(xxd -p "$D/bb010002-riletto.bin" | tr -d '\n')
h_new=$(hexpart "$D/bb010002-nuovo.bin" 24 32); h_rd=$(xxd -p "$D/bb010003-riletto.bin" | tr -d '\n')
[ "$s_new" = "$s_rd" ] && echo "BB010002: seme riletto = seme scritto" || echo "BB010002: DIVERSO"
[ "$h_new" = "$h_rd" ] && echo "BB010003: HMAC riletto = HMAC scritto" || echo "BB010003: diverso dai primi 32 byte scritti"

echo "--- sessione TLS (POV)"
O="$H/build/prova-tls"; rm -rf "$O"; mkdir -p "$O"
"$H/build/gxfp_capture" --psk-raw32 "$D/psk_raw32.bin" --pov --outdir "$O"; rc=$?
chown -R "${SUDO_USER:-root}" "$O"
ls -l "$O"
case $rc in
  0) echo "TLS OK: il sensore accetta la nuova chiave (immagini POV salvate)";;
  3) echo "TLS OK: il sensore accetta la nuova chiave (nessuna immagine POV in memoria, normale)";;
  *) echo "TLS non riuscita (codice $rc)";;
esac
