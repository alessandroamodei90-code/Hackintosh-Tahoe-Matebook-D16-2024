#!/bin/bash
# Compila gxfpmoc per macOS: libreria + gxfp_info, gxfp_psk_tool, gxfp_capture in ../build/.
# Usa src/io/dev_iokit.c (GXFP5130.kext) al posto di src/io/dev.c (Linux) e mbedTLS 3.6.8 da ../terzi.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
M="$H/../terzi/mbedtls-3.6.8"
O="$H/../build/gxfpmoc-obj"; B="$H/../build"
mkdir -p "$O"
CF=(-std=c11 -O2 -D_DARWIN_C_SOURCE -Wall -Wextra -Wpedantic -Wno-macro-redefined
    -I"$H/include" -I"$H/mac-include" -I"$H/demos/common" -I"$M/include")
LIBS=("$M/library/libmbedtls.a" "$M/library/libmbedx509.a" "$M/library/libmbedcrypto.a"
      -framework IOKit -framework CoreFoundation)
objs=()
for f in $(cd "$H" && find src -name '*.c' ! -path 'src/io/dev.c' | sort); do
  o="$O/$(echo "$f" | tr / _).o"
  xcrun clang "${CF[@]}" -c "$H/$f" -o "$o"
  objs+=("$o")
done
xcrun clang "${CF[@]}" -o "$B/gxfp_info"     "$H/demos/recovery/main.c" "${objs[@]}" "${LIBS[@]}"
xcrun clang "${CF[@]}" -o "$B/gxfp_psk_tool" "$H/demos/psk_tool/main.c" "${objs[@]}" "${LIBS[@]}"
xcrun clang "${CF[@]}" -o "$B/gxfp_capture"  "$H/demos/capture/main.c" "$H/demos/common/gxfp_tool.c" "${objs[@]}" "${LIBS[@]}"
echo "Creati: $B/gxfp_info $B/gxfp_psk_tool $B/gxfp_capture"
