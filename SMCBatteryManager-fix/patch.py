#!/usr/bin/env python3
"""Stop the momentary 1% battery reading in the official SMCBatteryManager 1.3.8 RELEASE (x86_64), by changing one byte.

In ACPIBattery::updateStaticStatus the condition
    if (connected == batteryInfo->connected && !batteryInfo->state.needUpdate)
loses its second half (testb $0x1 becomes testb $0x0), so the values of a battery that is already
connected are no longer cleared and read again.

usage: patch.py SMCBatteryManager SMCBatteryManager.patched
"""
import hashlib
import struct
import sys

ORIGINAL = "2f0b3525cd85"             # start of the SHA-256 of the official file
OLD = bytes.fromhex("f6406601")       # testb $0x1, 0x66(%rax)
WHERE = 0x1944                        # inside the x86_64 slice

if len(sys.argv) != 3:
    sys.exit(__doc__)
data = bytearray(open(sys.argv[1], "rb").read())
sha = hashlib.sha256(data).hexdigest()
if not sha.startswith(ORIGINAL):
    sys.exit("not the official 1.3.8 RELEASE file: " + sha)
count = struct.unpack(">I", data[4:8])[0]
slices = [struct.unpack(">5I", data[8 + 20 * i:28 + 20 * i]) for i in range(count)]
start, size = next((s[2], s[3]) for s in slices if s[0] == 0x01000007)
found = [i for i in range(start, start + size) if data[i:i + 4] == OLD]
if [i - start for i in found] != [WHERE]:
    sys.exit("instruction not found where expected")
data[found[0] + 3] = 0
open(sys.argv[2], "wb").write(data)
print("changed 1 byte at", hex(found[0] + 3), "SHA-256", hashlib.sha256(data).hexdigest())
