#!/bin/bash
# Scarica in terzi/ le due dipendenze che non stanno nel repo e compila mbedTLS:
#   mbedTLS 3.6.8 LTS (Apache-2.0, TLS-PSK verso il sensore) - controllo sha256
#   MacKernelSDK (Acidanthera, per compilare il kext)
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"; T="$H/terzi"; mkdir -p "$T/download"
V=3.6.8; SHA=bc54b818e87f49c0b3281dd85d24adaede0e63b4e822e3fbd49c005a38b9595b
F="$T/download/mbedtls-$V.tar.bz2"
[ -f "$F" ] || curl -fL -o "$F" "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$V/mbedtls-$V.tar.bz2"
echo "$SHA  $F" | shasum -a 256 -c -
[ -d "$T/mbedtls-$V" ] || tar -xjf "$F" -C "$T"
make -C "$T/mbedtls-$V" lib -j"$(sysctl -n hw.ncpu)" >"$T/mbedtls-build.log"
[ -d "$T/MacKernelSDK" ] || git clone --depth 1 https://github.com/acidanthera/MacKernelSDK "$T/MacKernelSDK"
echo "Dipendenze pronte in $T"
