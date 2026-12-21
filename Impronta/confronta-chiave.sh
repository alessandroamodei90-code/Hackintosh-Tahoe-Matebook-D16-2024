#!/bin/zsh
# Sola lettura su file: confronta i blocchi chiave letti all'avvio con l'originale (solo intestazioni e conteggi).
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}; D=/var/db/gxfp
n2=$(ls -t $D/bb010002-avvio-*.bin | head -1); n3=$(ls -t $D/bb010003-avvio-*.bin | head -1)
o2=$H/psk-backup/bb010002-originale.bin; o3=$H/psk-backup/bb010003-originale.bin
for p in "$o2 $n2" "$o3 $n3"; do
  set -- ${=p}
  echo "== $(basename $1) ($(stat -f %z $1) B)  vs  $(basename $2) ($(stat -f %z $2) B)"
  echo "byte diversi: $(cmp -l $1 $2 2>/dev/null | wc -l | tr -d ' ')"
  echo "originale, primi 48:"; xxd -l 48 $1 | cut -c10-49
  echo "avvio,     primi 48:"; xxd -l 48 $2 | cut -c10-49
done
