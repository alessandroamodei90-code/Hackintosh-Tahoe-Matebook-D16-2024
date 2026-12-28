#!/bin/bash
# Builds BarraLuminosita.kext. Run ./fetch-deps.sh once first. Output: build/BarraLuminosita.kext
set -e
H="$(cd "$(dirname "$0")" && pwd)"; R="$H"; N=BarraLuminosita; V=1.0.0; L="$R/deps/Lilu/Lilu"; SDK="$R/src/MacKernelSDK"; O="$R/build/$N.kext/Contents"
rm -rf "$R/build"; mkdir -p "$O/MacOS" "$R/build/obj"
F=(-arch x86_64 -std=c++17 -O2 -fapple-kext -fno-exceptions -fno-rtti -fno-stack-protector -fno-builtin -fno-asynchronous-unwind-tables -mno-red-zone -nostdinc -DKERNEL -DKERNEL_PRIVATE -D__APPLE__ -D__MACH__ -I"$SDK/Headers" -I"$L" -I"$H" -mmacosx-version-min=10.6 -DAPPLE_KEXT_ASSERTIONS=1 -DDRIVER_PRIVATE -DAPPLE -DNeXT -fno-common -fasm-blocks -mmmx -msse -msse2 -msse3 -mssse3 -mfpmath=sse -fno-non-call-exceptions -DPRODUCT_NAME=$N -DMODULE_VERSION=$V -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -Wno-vla -Wno-ossharedptr-misuse)
xcrun clang++ "${F[@]}" -c "$H/$N.cpp" -o "$R/build/obj/a.o"
xcrun clang++ "${F[@]}" -c "$L/Library/plugin_start.cpp" -o "$R/build/obj/b.o"
xcrun ld -arch x86_64 -kext -undefined dynamic_lookup -no_fixup_chains -macos_version_min 10.6 -o "$O/MacOS/$N" "$R"/build/obj/*.o "$SDK/Library/x86_64/libkmod.a"
xcrun strip -S "$O/MacOS/$N"
python3 - "$O/Info.plist" $N $V <<'P'
import plistlib,sys
f,n,v=sys.argv[1:];i='local.'+n
libs={x:'10.0.0' for x in ['com.apple.kpi.bsd','com.apple.kpi.dsep','com.apple.kpi.iokit','com.apple.kpi.libkern','com.apple.kpi.mach','com.apple.kpi.unsupported']};libs['as.vit9696.Lilu']='1.2.0'
plistlib.dump(dict(CFBundleIdentifier=i,CFBundleExecutable=n,CFBundleName=n,CFBundlePackageType='KEXT',CFBundleVersion=v,CFBundleShortVersionString=v,OSBundleCompatibleVersion=v,OSBundleRequired='Root',OSBundleLibraries=libs,IOKitPersonalities={i:dict(CFBundleIdentifier=i,IOClass=n,IOMatchCategory=n,IOProviderClass='IOResources',IOResourceMatch='IOKit')}),open(f,'wb'))
P
