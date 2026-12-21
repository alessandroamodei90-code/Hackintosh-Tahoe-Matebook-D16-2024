#!/bin/bash
# Compila gxfp_fp (registrazione/verifica) in ../build/. Richiede prima gxfpmoc/build-mac.sh.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"; G="$H/../gxfpmoc"; B="$H/../build"; M="$H/../terzi/mbedtls-3.6.8"
bash "$G/build-mac.sh" >/dev/null
O="$B/match-obj"; mkdir -p "$O"
SH=(-std=gnu11 -O2 -Wall -Wno-unused-function -I"$H/glibshim" -I"$H" -DGLIB_SHIM)
xcrun clang "${SH[@]}" -c "$H/sigfm.c" -o "$O/sigfm.o"
xcrun clang "${SH[@]}" -c "$H/goodix_sift.c" -o "$O/goodix_sift.o"
xcrun clang "${SH[@]}" -Wextra -I"$G/include" -I"$G/mac-include" -I"$G/demos/common" -c "$H/gxfp_fp.c" -o "$O/gxfp_fp.o"
xcrun clang -std=c11 -O2 -D_DARWIN_C_SOURCE -Wall -I"$G/include" -I"$G/mac-include" -I"$G/demos/common" -I"$M/include" \
  -c "$G/demos/common/gxfp_tool.c" -o "$O/gxfp_tool.o"
xcrun clang -o "$B/gxfp_fp" "$O"/*.o "$B"/gxfpmoc-obj/*.o \
  "$M/library/libmbedtls.a" "$M/library/libmbedx509.a" "$M/library/libmbedcrypto.a" \
  -framework IOKit -framework CoreFoundation -framework Security -framework OpenDirectory -lm
echo "Creato $B/gxfp_fp"
xcrun clang "${SH[@]}" -c "$H/gxfp_tune.c" -o "$B/match-tune.o"
xcrun clang -o "$B/gxfp_tune" "$B/match-tune.o" "$O/sigfm.o" "$O/goodix_sift.o" -lm
echo "Creato $B/gxfp_tune"
