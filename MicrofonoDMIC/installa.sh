#!/bin/bash
# Installa il componente audio del microfono interno (si toglie con rimuovi.sh)
set -euo pipefail
cd "$(dirname "$0")"
dest=/Library/Audio/Plug-Ins/HAL/TGLDmic.driver
[ ! -e "$dest" ] || { echo "Già installato: $dest"; exit 1; }
codesign -v TGLDmic.driver
sudo mkdir -p /Library/Audio/Plug-Ins/HAL
sudo ditto TGLDmic.driver "$dest"
sudo chown -R root:wheel "$dest"
sudo chmod -R go-w "$dest"
echo "Installato. Ora riavvia dalla chiavetta."
