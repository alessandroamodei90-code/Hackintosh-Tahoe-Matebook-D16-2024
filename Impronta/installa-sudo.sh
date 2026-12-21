#!/bin/zsh
# Installa l'impronta per sudo: servizio gxfpd (LaunchDaemon) + pam_gxfp.so in /etc/pam.d/sudo_local.
# Uso:  sudo ./installa-sudo.sh            disinstalla: sudo ./installa-sudo.sh disinstalla
# La password di sudo funziona sempre. Senza GXFP5130.kext (avvio dalla EFI interna)
# il servizio risponde subito "errore" e sudo chiede la password come prima.
set -e
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}
U=${SUDO_USER:-}
PLIST=/Library/LaunchDaemons/local.gxfpd.plist
LINE="auth       sufficient     /usr/local/lib/pam/pam_gxfp.so timeout=10"

if [[ $1 == disinstalla ]]; then
  [[ -f /etc/pam.d/sudo_local ]] && sed -i '' '/pam_gxfp.so/d' /etc/pam.d/sudo_local
  launchctl bootout system $PLIST 2>/dev/null || true
  [[ -f /Library/LaunchAgents/local.gxfp-agent.plist ]] && $H/sblocco.sh disattiva
  rm -f $PLIST /usr/local/bin/gxfp_fp /usr/local/lib/pam/pam_gxfp.so
  echo "disinstallato (le impronte restano in /var/db/gxfp)"; exit 0
fi
[[ -n $U && $U != root ]] || { echo "lancialo con sudo dal tuo utente"; exit 1; }

# 1. impronta registrata come "indice" -> legata all'utente: <utente>-indice
cd /var/db/gxfp
for ext in gxt adapt; do
  if [[ -f indice.$ext && ! -f $U-indice.$ext ]]; then mv indice.$ext $U-indice.$ext; fi
done
tpl=( $U.gxt(N) $U-*.gxt(N) )
(( ${#tpl} )) || { echo "nessuna impronta registrata per $U"; exit 1; }
echo "impronte di $U: ${tpl[*]}"

# 2. programmi
install -d -m 755 /usr/local/bin /usr/local/lib/pam
install -m 755 -o root -g wheel $H/build/gxfp_fp /usr/local/bin/gxfp_fp
install -m 444 -o root -g wheel $H/build/pam_gxfp.so /usr/local/lib/pam/pam_gxfp.so

# 3. servizio
cat > $PLIST <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>local.gxfpd</string>
	<key>ProgramArguments</key><array><string>/usr/local/bin/gxfp_fp</string><string>daemon</string></array>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><true/>
	<key>ThrottleInterval</key><integer>10</integer>
	<key>ExitTimeOut</key><integer>3</integer>
	<key>StandardOutPath</key><string>/var/log/gxfpd.log</string>
	<key>StandardErrorPath</key><string>/var/log/gxfpd.log</string>
</dict>
</plist>
EOF
chown root:wheel $PLIST; chmod 644 $PLIST
launchctl bootout system $PLIST 2>/dev/null || true
launchctl bootstrap system $PLIST
sleep 1
[[ -S /var/run/gxfpd.sock ]] && echo "servizio gxfpd attivo" || { echo "servizio non partito: vedi /var/log/gxfpd.log"; exit 1; }

# 4. sudo (sudo_local sopravvive agli aggiornamenti di macOS)
[[ -f /etc/pam.d/sudo_local ]] || cp /etc/pam.d/sudo_local.template /etc/pam.d/sudo_local
grep -q pam_gxfp.so /etc/pam.d/sudo_local || print -r -- "$LINE" >> /etc/pam.d/sudo_local
echo "--- /etc/pam.d/sudo_local:"; grep -v '^#' /etc/pam.d/sudo_local
echo "Fatto. Prova in una NUOVA scheda del Terminale:  sudo -k && sudo true"
