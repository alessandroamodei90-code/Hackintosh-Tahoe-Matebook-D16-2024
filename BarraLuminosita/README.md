# BarraLuminosita

🇬🇧 **English** · 🇮🇹 [Italiano](README.it.md)

"Brightness bar": a small [Lilu](https://github.com/acidanthera/Lilu) plugin for macOS 26 Tahoe that stops the brightness bar from
bouncing back after a brightness key press.

## The fault

When a panel does not declare hardware smoothing, CoreBrightness splits each key press into 10 small changes and sends a
notification for each. On this laptop they arrived out of order and the bar kept the last one received. The light itself
ended at the right level, which made the fault hard to see.

| | Without the kext | With the kext |
|---|---|---|
| Notifications per press | 10, shuffled | 1 |
| Last notification = final level | wrong in 142 of 149 recorded presses | right in 4 of 4 simulated steps |

## The fix

The cause and the fix were found by **[hatsn71](https://github.com/hatsn71/hackintosh-radeon-610m)** (patch 0073, GPL-2.0). In
`DSDeviceNew`, `movb $1,0x2d(%rbx)` becomes `movb $0,0x2d(%rbx)`. This kext applies that one byte in memory, when macOS loads the
page. No file is modified. It checks 15 bytes at a fixed place in the page; if Apple changes that code, the kext does nothing.

- Tested on macOS 26.7.5 (25G450) only, Huawei MateBook D16 2024. It loads only on Tahoe.
- Without a fade the light then changes in one jump per press:
  [SmoothBacklight](https://github.com/alessandroamodei90-code/SmoothBacklight) brings the glide back.
- It does not fix a bar that bounces while **dragging**. Here that stopped after removing BrightnessKeys.kext and SSDT-BRT-DOS.
- It hooks `_cs_validate_page` and `_cs_validate_range`, as some other Lilu plugins do.

## Install

Take `BarraLuminosita.kext` from `EFI/OC/Kexts` or build it, and add it to `config.plist` after Lilu. Turn it off with the
boot-arg `-barraoff`. To check: `ioreg -l -d1 | grep BarraLuminosita` shows `BarraLuminositaPronta = Yes` (hook installed) and
`BarraLuminositaPagine = 1` (pages changed).

## Build

```bash
./fetch-deps.sh     # Lilu 1.7.2 and MacKernelSDK (commit 05094e5)
./build.sh          # -> build/BarraLuminosita.kext
```

`test/test.cpp` runs the matching code on the real CoreBrightness page and on the whole shared cache. Run it without the kext.

## Licence

GPL-2.0-only, see [LICENSE](LICENSE). Lilu's `plugin_start.cpp`, compiled in, is BSD-3-Clause. Written with the help of Claude (Anthropic).
