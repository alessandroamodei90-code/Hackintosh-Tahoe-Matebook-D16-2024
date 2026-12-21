#!/bin/zsh
# Sblocco della schermata di blocco con l'impronta (il login all'avvio chiede sempre la password).
#   sudo ./sblocco.sh attiva [--pw]   (--pw: salva di nuovo la password, es. dopo averla cambiata)
#   sudo ./sblocco.sh disattiva       (toglie agente e password salvata)
# Richiede installa-sudo.sh gia' eseguito (servizio gxfpd).
set -e
[[ $EUID -eq 0 ]] || { echo "serve sudo"; exit 1; }
H=${0:A:h}
U=${SUDO_USER:-$(stat -f %Su /dev/console)}
UID_=$(id -u $U)
AG=/Library/LaunchAgents/local.gxfp-agent.plist
DM=/Library/LaunchDaemons/local.gxfpd.plist
KC=/Library/Keychains/System.keychain

if [[ $1 == disattiva ]]; then
  launchctl bootout gui/$UID_ $AG 2>/dev/null || true
  rm -f $AG /usr/local/bin/gxfp-agent
  security delete-generic-password -s gxfp-unlock -a $U $KC >/dev/null 2>&1 || true
  echo "sblocco con impronta disattivato (password tolta dal portachiavi)"; exit 0
fi
[[ $1 == attiva ]] || { echo "uso: attiva [--pw] | disattiva"; exit 1; }
[[ -f $DM ]] || { echo "prima esegui installa-sudo.sh"; exit 1; }

# 1. servizio aggiornato (con il canale per l'agente)
install -m 755 -o root -g wheel $H/build/gxfp_fp /usr/local/bin/gxfp_fp
launchctl bootout system $DM 2>/dev/null || true
launchctl bootstrap system $DM
sleep 1
[[ -S /var/run/gxfpd-agent.sock ]] || { echo "servizio non partito: vedi /var/log/gxfpd.log"; exit 1; }

# 2. agente: sostituito solo se cambiato (il permesso Accessibilita' e' legato al binario)
NUOVO=0
if ! cmp -s $H/build/gxfp-agent /usr/local/bin/gxfp-agent; then
  install -m 755 -o root -g wheel $H/build/gxfp-agent /usr/local/bin/gxfp-agent
  NUOVO=1
fi

# 3. password (una volta, o con --pw)
if [[ $2 == --pw ]] || ! security find-generic-password -s gxfp-unlock -a $U $KC >/dev/null 2>&1; then
  /usr/local/bin/gxfp_fp setpw $U
fi

# 4. agente nella sessione utente
cat > $AG <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>local.gxfp-agent</string>
	<key>ProgramArguments</key><array><string>/usr/local/bin/gxfp-agent</string></array>
	<key>LimitLoadToSessionType</key><array><string>Aqua</string></array>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><true/>
	<key>ThrottleInterval</key><integer>10</integer>
	<key>StandardErrorPath</key><string>/tmp/gxfp-agent.log</string>
</dict>
</plist>
PL
chown root:wheel $AG; chmod 644 $AG
launchctl bootout gui/$UID_ $AG 2>/dev/null || true
launchctl bootstrap gui/$UID_ $AG

if (( NUOVO )); then
  echo
  echo "Permesso Accessibilita' (una volta): Impostazioni di Sistema > Privacy e sicurezza > Accessibilita'"
  echo "  -> + -> Cmd+Shift+G -> /usr/local/bin/gxfp-agent -> attivalo"
  echo "  poi: launchctl kickstart -k gui/$UID_/local.gxfp-agent"
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" 2>/dev/null || true
fi
echo "Fatto."
