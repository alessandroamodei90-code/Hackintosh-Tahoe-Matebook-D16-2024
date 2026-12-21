#!/bin/zsh
# Da lanciare PRIMA di avviare Windows: aggiorna il servizio e sospende la riscrittura automatica della chiave,
# cosi' al ritorno macOS non cancella la chiave appena creata da Windows. La riattiva importa-chiave-windows.sh.
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}
install -m 755 -o root -g wheel $H/build/gxfp_fp /usr/local/bin/gxfp_fp
touch /var/db/gxfp/non-riscrivere; chmod 600 /var/db/gxfp/non-riscrivere
launchctl kickstart -k system/local.gxfpd
echo "Pronto: riscrittura sospesa. Ora riavvia in Windows (fino all'importazione l'impronta su macOS non funziona: usa la password)."
