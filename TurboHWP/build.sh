#!/bin/bash
# Compila TurboHWP.kext con i Command Line Tools. SDK = https://github.com/acidanthera/MacKernelSDK, LILU = Lilu.kext DEBUG.
set -euo pipefail
S=$(cd "$(dirname "$0")" && pwd); LILU=${LILU:-$HOME/Downloads/Lilu.kext}/Contents/Resources
SDK=${SDK:?indica la cartella MacKernelSDK}; N=TurboHWP; BID=local.hackintosh.TurboHWP; V=0.1.1
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
F=(-arch x86_64 -mkernel -nostdinc -fno-builtin -fno-common -fno-stack-protector -mmacosx-version-min=13.0 -DKERNEL -DKERNEL_PRIVATE
   -DDRIVER_PRIVATE -DAPPLE -DNeXT -DPRODUCT_NAME=$N -DMODULE_VERSION=$V -isystem "$SDK/Headers"
   "-I$LILU" "-I$LILU/Headers" -O2)
X=(-std=gnu++17 -nostdinc++ -fno-exceptions -fno-rtti -fapple-kext -Wall -Wno-deprecated-declarations)
cat > "$W/info.c" <<C
#include <mach/mach_types.h>
#include <mach/kmod.h>
extern kern_return_t ${N}_kern_start(kmod_info_t *ki, void *data);
extern kern_return_t ${N}_kern_stop(kmod_info_t *ki, void *data);
__attribute__((visibility("default"))) KMOD_EXPLICIT_DECL($BID, "$V", ${N}_kern_start, ${N}_kern_stop)
__private_extern__ kmod_start_func_t *_realmain = 0;
__private_extern__ kmod_stop_func_t *_antimain = 0;
__private_extern__ int _kext_apple_cc = __APPLE_CC__;
C
clang "${F[@]}" -c "$W/info.c" -o "$W/info.o"
clang++ "${F[@]}" "${X[@]}" -c "$S/src/$N.cpp" -o "$W/main.o"
clang++ "${F[@]}" "${X[@]}" -c "$LILU/Library/plugin_start.cpp" -o "$W/plugin.o"
K=$S/build/$N.kext; rm -rf "$K"; mkdir -p "$K/Contents/MacOS"; cp "$S/Info.plist" "$K/Contents/"
clang++ -arch x86_64 -mkernel -nostdlib -static -Xlinker -kext -Xlinker -export_dynamic -mmacosx-version-min=13.0 \
  "$W/info.o" "$W/main.o" "$W/plugin.o" "$SDK/Library/x86_64/libkmod.a" -lcc_kext -o "$K/Contents/MacOS/$N"
plutil -lint "$K/Contents/Info.plist"; echo "OK: $K"
