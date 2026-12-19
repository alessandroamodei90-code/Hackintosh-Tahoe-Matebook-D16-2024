#!/bin/bash
# Toglie il componente audio del microfono interno
set -euo pipefail
dest=/Library/Audio/Plug-Ins/HAL/TGLDmic.driver
[ -e "$dest" ] || { echo "Non installato."; exit 0; }
sudo rm -rf "$dest"
echo "Rimosso. Riavvia il PC."
