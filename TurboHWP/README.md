# TurboHWP

🇬🇧 **English** · 🇮🇹 [Italiano](README.it.md)

Lilu plugin that lets the fast cores of an Alder Lake mobile processor (CPUID `0x9A`, 4.4 GHz parts) reach their full turbo, with
the charger connected. Tested only on the i5-12450H of the MateBook D16 2024 with macOS 26 (Darwin 25.6.0). It compares the kernel code
byte by byte and does nothing if it differs, so **a macOS update can switch it off until it is adapted**.

**Why.** macOS counts the CPU level in steps of 100 MHz. On these fast cores a step is about 79 MHz, so asking for 44 gives 3.4 GHz
instead of 4.4. TurboHWP changes that request, and only that one, to the highest level the core reports (56). Efficient cores and the
power and temperature limits are not touched.

**Changes.**

| Version | |
|---|---|
| 0.1.1 | Turbo always on with the charger. This is the compiled copy in this repository |
| 0.1.2 | Any user can switch it (`debug.turbohwp_on`), so an app can do it without a password |
| 0.1.3 | Keeps the energy preference (EPP) macOS asked for. Earlier versions set it to 0: with every core busy at the 35 W limit, the efficient cores fell to 1.2 GHz and the CPU did about 13% less work than without turbo |

No fixed preference is best for both cases: 0 gives 4.39 GHz on one core, macOS's value (128) gives 3.79 GHz but no loss with all
cores busy. [Soglia Batteria](https://github.com/alessandroamodei90-code/SogliaBatteria) 1.9 changes it with the load.
Measurements: [`test/misure-20261231.txt`](test/misure-20261231.txt).

| sysctl | Meaning |
|---|---|
| `debug.turbohwp` | status, read only |
| `debug.turbohwp_on` | 1 = on (at boot), 0 = off. It is always inactive on battery |
| `debug.turbohwp_epp` | -1 = macOS's preference (at boot), or 0–255: 0 speed, 255 saving |
| `debug.turbohwp_desired` | 1 = ask for level 56 (at boot), 0 = the CPU decides. For tests |

They need no password: any program on the Mac can change them. Boot argument `-turbooff`: the kext installs nothing.

**Build:** `SDK=/path/to/MacKernelSDK LILU=/path/to/Lilu.kext ./build.sh`, with the DEBUG release of Lilu. Then replace the kext in
`EFI/OC/Kexts`, from a USB stick first.

Derived from the HWP part of [IntelHybridCores](https://github.com/rodgod-rr/IntelHybridCores). MIT, see [LICENSE](LICENSE).
