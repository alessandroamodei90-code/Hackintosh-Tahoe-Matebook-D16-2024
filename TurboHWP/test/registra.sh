#!/bin/bash
# Registra per 12 minuti stato del kext, alimentazione, frequenza e temperatura.
T=$(cd "$(dirname "$0")" && pwd); S=/Applications/Stats.app/Contents/Resources/smc; end=$(( $(date +%s) + 720 ))
while [ "$(date +%s)" -lt $end ]; do
 st=$(sysctl -n debug.turbohwp); echo "$(date +%H:%M:%S) | $(pmset -g batt | head -1 | cut -d"'" -f2) | $(echo "$st" | head -1) | P modificati: $(echo "$st" | grep -c 'new=383804') | $("$T/freq" 1 1.5 | grep 'core P' | grep -oE 'mediana [0-9.]+') | $($S list 2>/dev/null | grep -E '^\[TC0P' | awk '{print $NF}')C"
 sleep 5
done; echo fine
