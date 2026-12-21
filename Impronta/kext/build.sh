#!/bin/bash
# Compila GXFP5130.kext. Serve MacKernelSDK (https://github.com/acidanthera/MacKernelSDK):
# lo scarica ../scarica-dipendenze.sh in ../terzi, oppure indica la cartella con SDK=...
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"; N=GXFP5130; V=0.1.1
SDK=${SDK:-$H/../terzi/MacKernelSDK}; B="$H/../build"; O="$B/$N.kext/Contents"
rm -rf "$B/$N.kext" "$B/obj"; mkdir -p "$O/MacOS" "$B/obj"
F=(-arch x86_64 -O2 -fno-builtin -fno-common -mno-red-zone -fno-stack-protector -fno-asynchronous-unwind-tables -nostdinc
   -mkernel -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -DAPPLE -DNeXT -D__APPLE__ -D__MACH__ -I"$SDK/Headers"
   -mmacosx-version-min=10.6 -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations)
xcrun clang++ "${F[@]}" -std=c++17 -fapple-kext -fno-exceptions -fno-rtti -Wno-ossharedptr-misuse -c "$H/$N.cpp" -o "$B/obj/a.o"
xcrun clang "${F[@]}" -c "$H/kmod_info.c" -o "$B/obj/b.o"
xcrun ld -arch x86_64 -kext -undefined dynamic_lookup -no_fixup_chains -macos_version_min 10.6 \
  -o "$O/MacOS/$N" "$B"/obj/*.o "$SDK/Library/x86_64/libkmod.a"
xcrun strip -S "$O/MacOS/$N"
python3 -I - "$O/Info.plist" $N $V <<'P'
import plistlib,sys
f,n,v=sys.argv[1:];i='local.'+n
libs={x:'12.0.0' for x in ['com.apple.kpi.iokit','com.apple.kpi.libkern','com.apple.kpi.mach','com.apple.kpi.unsupported']}
libs['com.apple.iokit.IOACPIFamily']='1.0.0d1'
plistlib.dump(dict(CFBundleIdentifier=i,CFBundleExecutable=n,CFBundleName=n,CFBundlePackageType='KEXT',
  CFBundleInfoDictionaryVersion='6.0',CFBundleVersion=v,CFBundleShortVersionString=v,OSBundleRequired='Root',
  OSBundleLibraries=libs,
  IOKitPersonalities={n:dict(CFBundleIdentifier=i,IOClass=n,IOProviderClass='IOACPIPlatformDevice',IONameMatch='GXFP5130',IOProbeScore=1000)}),open(f,'wb'))
P
echo "Creato $B/$N.kext"
