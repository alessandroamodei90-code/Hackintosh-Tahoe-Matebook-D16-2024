# Huawei MateBook D16 (2024) – Hackintosh macOS Tahoe

🇬🇧 **English** · 🇮🇹 [Italiano](README.it.md)

A personal archive of everything done to run macOS Tahoe (OpenCore) on the MateBook D16 2024,
plus the drivers and tools used for Windows 11 in dual boot.

> ⚠️ In this repo's `config.plist`, **serial number, MLB, SystemUUID and ROM have been replaced with placeholders**.
> Before using it, generate your own values with GenSMBIOS (model `MacBookPro16,2`) or put back the ones you already use,
> otherwise iCloud/iMessage won't work.

## Hardware

| Component | Details |
|---|---|
| Laptop | Huawei MateBook D16 2024 (PCI subsystem 19E5:3E73) |
| CPU | Intel Core i5-12450H (Alder Lake-H) |
| iGPU | Intel UHD 0x46A3 – driven by **WhateverXe** |
| RAM | 16 GB |
| Display | 1920x1200 eDP, CSOT MNG007QS1-2 panel (EDID 0x0E6F / 0x162D) |
| Audio | Conexant SN6140 (14F1:1F87) on Intel HDA 8086:51C8; digital microphones (DMIC) on Intel SST |
| Wi-Fi / BT | Intel (PCI 8086:51F0) – ForbiddenItlwm + IntelBluetoothFirmware |
| Trackpad | I2C (VoodooI2C + VoodooI2CHID, GPIO) |
| SMBIOS | MacBookPro16,2 |
| BIOS | 1.13 – only Secure Boot needs to be disabled |
| macOS | Tahoe 26.7.4 (25G429) |

## What's in the repo

Folder and file names are in Italian; this table says what each one is.

| Folder | Contents |
|---|---|
| `EFI/` | The complete EFI in use (OpenCore, kexts, SSDTs, drivers, themes). Copy it as-is to the EFI partition |
| `TurboHWP/` | Source of a kext made for the CPU's turbo/HWP (build with `build.sh`; needs [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK), not included) |
| `MicrofonoDMIC/` | Internal microphone: TGLDmic kext + audio plug-in adapted to the MateBook (`modifiche_matebook.diff`), `installa.sh` (install) / `rimuovi.sh` (remove) scripts, original sources in `src/` |
| `Sensori/` | Menu bar app showing CPU, GPU, temperatures, power draw (watts) and battery (build with `build.sh`) |
| `Ponte/` | "Android file transfer" app (MTP over USB) |
| `DriverWindows/` | Wi-Fi and trackpad drivers for installing Windows 11 (instructions in `LEGGIMI.txt`, Italian) |
| `plugin-SmoothBacklight/` | Source of the Lilu plugin for smooth brightness changes, with tests (`build.sh`, needs the Lilu SDK), and `leggi-sensore.c` to read the ambient light sensor |
| `SSDT-sorgenti/` | `.dsl` sources of every SSDT in use, to open with MaciASL |
| `Note/` | A feature request prepared for WhateverXe (brightness transitions). Superseded by the SmoothBacklight plugin, kept for reference |

The `config_*_prima_del_*.plist` files in TurboHWP and MicrofonoDMIC are configs saved before each change ("prima del" = "before"); they have no serials either.

## Boot args in use

```
keepsyms=1 -allow3d -igfxdvmt -disablegfxfirmware -btleadv ctrsmt=full
-wex-s0-csb-resync -wex-d13-dc9-pwroff
-s0ixgpureset -s0ixpwrbtnwake -s0ixwifipm -s0ixlpssd3 -s0ixacnortc -s0ixecwake -s0ixclkpm -s0ixhdapm -s0ixtpmidle
alcid=170 lilucpu=16 -tgldmicadlsvc
```

SIP: `csr-active-config = 030A0000`. SecureBootModel: Disabled.

## How each problem was solved

**Sleep / wake (S0ix)** – The laptop has no S3: it uses [S0ixStandby](https://github.com/labrouss/S0ixStandby) by labrouss.
- `-wex-s0-csb-resync` is essential with WhateverXe, otherwise the screen doesn't come back.
- **Current result:** reaches S0i3.0 with **SLP_S0 at 99.9%**, **package PC10 at 99%**, **core CC7 at 99%**;
  sleep drain about **0.48% battery per hour**.
- Earlier stable baseline, now superseded: `-s0ixwifipm -s0ixpwrbtnwake` (stopped at PC8). All the `-s0ix…` boot args listed above are now used.
- ❌ **Don't use `-s0ixd3`**: it hangs on wake (first the trackpad, then everything), especially on battery.
- `-s0ixpcidump` on its own is harmless (diagnostics only).
- Support kexts: `DeepIdleInputWake.kext` + SSDT-DEEPIDLE, SSDT-LIDWAKE.
  SSDT-PEPFWD was removed: S0ixStandby already uses the original `PEPD` device directly.
- One night on battery (8 h 17 min, lid closed): **78% → 75%**, about 0.4%/h, with 11 short macOS maintenance wakes. Wakes in 2.3 s when the lid is opened.

**Audio** – Works with `alcid=170` (previously through HDAUniversal in /Library/Extensions).

**Internal microphone** – It's a DMIC wired to the Intel SST DSP, not to the codec: it needs TGLDmic (see `MicrofonoDMIC/`) with the `-tgldmicadlsvc` boot arg.

**USB** – Map made with USBToolBox, now `USBMap.kext` + `XHCI-unsupported.kext`. UTBDefault is no longer needed.

**Brightness** – SSDT-PNLF (`_UID 19`), SSDT-BRT-DOS, BrightnessKeys.kext and the **SmoothBacklight.kext** plugin.
- *Keys (SSDT-BRT-DOS).* The BIOS sends Fn+F1/F2 to the graphics device (`Notify(DD1F)`) only if bit 2 of `DSEN` is set
  and `DIDX` is `0x0400`. On Windows they are set by `GFX0._DOS` and the graphics driver; on macOS they stay at zero.
  SSDT-BRT-DOS sets them at boot, on macOS only, so BrightnessKeys gets the keys through the BIOS's own path.
  It replaced SSDT-BRT-EC and the `_Q0A/_Q0B → XQ0A/XQ0B` renames.
- *Smooth transitions (SmoothBacklight 1.4.0).* A Lilu plugin made for this laptop: it smooths the brightness changes
  macOS makes, which would otherwise jump in steps. It only patches the TGL framebuffer's `bklt` call,
  after checking the bytes are the expected ones. The minimum is about 1% light, so the screen never goes fully dark.
  Disable it with the `-smbloff` boot arg. It's experimental: tested only with the WhateverXe 0.8.6 in this repo.
- The macOS brightness bar bounces a little at minimum and maximum: macOS draws it and the cause is unknown.

**ACPI: compared with the original BIOS** – Every SSDT and patch was compared with the BIOS's original tables
(DSDT and SSDT 1–18), to keep only what is really needed. ACPI patches went from 6 to **just one** (`_OSI → XOSI`).

| Removed | Why |
|---|---|
| SSDT-GPI0 + `_STA` rename | The BIOS already enables the GPIO (`GPHD = 0`, name `INTC1055`); VoodooGPIO works without it |
| `PNLF → XNLF` rename | In the DSDT, `PNLF` is a variable belonging to something else, not the display |
| SSDT-BRT-EC + `_Q0A/_Q0B` renames | Replaced by SSDT-BRT-DOS |
| SSDT-PEPFWD | Not needed: `PEPD` is already visible to macOS |
| SSDT-ALSD + `_STA` rename | The light sensor always returns 60138 lux (a BIOS filler value), so auto-brightness can't work |
| SSDT-TPXX-I2C0 | Old trackpad variant, already disabled |

Kept on purpose: **XOSI**, because the BIOS sets `OSYS` in `PC00._INI` and uses it right away to set up the trackpad
(`TPD0._INI`), so setting it later wouldn't help; **SSDT-TPXX-I2C0-GPIO**, because the BIOS trackpad (`TPD0`, `BLTP7840`)
sits under `PC00`, not under `I2C0` where VoodooI2C looks for it.

**EC / keyboard** – Kernel patch `AppleACPIEC: skip IBF SCI wait after first timeout` (specific to 26.7.4 / 25G429: recheck it after every macOS update).

**CPU** – CpuTopologyRebuild (`ctrsmt=full`), "force HT enabled" patch, `lilucpu=16`, TurboHWP.kext.

## Current status

- macOS boot: about **30 seconds** (previously about 2 minutes).
- Dual boot: **Windows shows up in the OpenCore menu** and boots normally.
- Sleep: deep S0i3.0, about 0.4%/h, tested for a whole night on battery (details above).
- Brightness: keys and slider with smooth transitions (SmoothBacklight). Simplified ACPI: 13 SSDTs and a single patch.
- Configuration updated on 21 December 2026.

## Known issues

- Fingerprint reader: doesn't work (normal on a Hackintosh).
- Light sensor: effectively missing (see the ACPI section), so no auto-brightness.
- The trackpad can't wake the laptop from deep sleep: use the space bar or open the lid.
- WhateverXe: only **0.8.6** is stable. 0.8.7 leaves the screen black after the display turns off, 0.9.0 freezes.

## Installing from scratch

1. BIOS: disable Secure Boot.
2. Copy `EFI/` to the EFI partition (a USB stick to test first, then the internal disk).
3. Put your own SMBIOS data back in `config.plist` (GenSMBIOS, MacBookPro16,2).
4. After installing: run `MicrofonoDMIC/installa.sh` for the microphone.
5. For Windows: see `DriverWindows/LEGGIMI.txt` (Italian).
