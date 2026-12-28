#!/bin/bash
# Downloads the build dependencies at the versions the kext was built with.
set -e
H="$(cd "$(dirname "$0")" && pwd)"
[ -d "$H/deps/Lilu" ] || git clone -q --depth 1 --branch 1.7.2 https://github.com/acidanthera/Lilu.git "$H/deps/Lilu"
if [ ! -d "$H/src/MacKernelSDK" ]; then
  git clone -q https://github.com/acidanthera/MacKernelSDK.git "$H/src/MacKernelSDK"
  git -C "$H/src/MacKernelSDK" checkout -q 05094e5
fi
echo "Lilu 1.7.2 and MacKernelSDK 05094e5 ready. Now: ./build.sh"
