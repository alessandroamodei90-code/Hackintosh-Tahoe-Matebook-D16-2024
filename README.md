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
| Fingerprint | Goodix GXFP5130 in the power button, behind the EC eSPI mailbox (not USB) – own kext, see [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS) |
| SMBIOS | MacBookPro16,2 |
| BIOS | 1.13 – only Secure Boot needs to be disabled |
| macOS | Tahoe 26.7.5 (25G450) |

## What's in the repo

Folder and file names are in Italian; this table says what each one is.

| Folder | Contents |
|---|---|
| `EFI/` | The complete, stable EFI (OpenCore, kexts, SSDTs, drivers, themes). Apple's `apfs_aligned.efi` and `HfsPlus.efi` are not included: see "Installing from scratch" before copying it to the EFI partition |
| `LICENSES/` | Licence texts and source links for everything in `EFI/` ([table](LICENSES/README.md)) |
| `TurboHWP/` | Source of the kext that lets the fast cores reach 4.4 GHz on the charger ([README](TurboHWP/README.md)). The source is 0.1.3; the compiled copies here (`EFI` and `TurboHWP/build`) are still 0.1.1, with the turbo always on when the charger is connected. Build it with `build.sh`; needs [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK), not included |
| `MicrofonoDMIC/` | Internal microphone: TGLDmic kext + audio plug-in adapted to the MateBook (`modifiche_matebook.diff`), `installa.sh` (install) / `rimuovi.sh` (remove) scripts, original sources in `src/` |
| `Impronta/` | Moved to its own repository. Fingerprint reader in the power button (Goodix GXFP5130) for `sudo` and the lock screen: kext, SSDT, daemon, PAM module, unlock agent and the Impronta app. See [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS) |
| `Sensori/` | Menu bar app showing CPU, GPU, temperatures, power draw (watts) and battery. An optional tile on the desktop (off by default, turn it on in the settings) shows the CPU and SSD temperatures live, with a 10-minute chart; it is drawn by the app, it is not a macOS widget. The list of the busiest programs is read only while the menu bar panel is open; so are the speed of the two fans and six internal temperatures, which need SogliaBatteria.kext 1.1. Version 1.8 also shows the real GPU frequency, if WhateverXe reports it: all the time with the optional patch in `WhateverXe-D16/`, otherwise only while the panel is open and for a limited number of readings per boot. After a graphics hang it shows a warning in the menu bar until the next reboot, because the GPU can stay slow. `build.sh` builds it and installs it in /Applications. Shortcuts actions: read a sensor, summary, show the window (see below) |
| `Trasferimento-file-Android/` | "Trasferimento file Android" (Android file transfer) app, MTP over USB. `build.sh` builds it and installs it in /Applications. Shortcuts actions: phone status, copy files to the phone, copy recent photos to the Mac (see below) |
| `DriverWindows/` | How to get the Wi-Fi and trackpad drivers for installing Windows 11 (`LEGGIMI.txt`, Italian and English). The driver files themselves are not included |
| `BarraLuminosita/` | Lilu plugin that stops the macOS brightness bar from bouncing after a key press (source, test, licence). The compiled kext is in `EFI/` |
| `plugin-SmoothBacklight/` | Moved to its own repository: [SmoothBacklight](https://github.com/alessandroamodei90-code/SmoothBacklight) (Lilu plugin for smooth brightness changes, with tests and the light sensor reader) |
| Battery charge limit | Separate project: [SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria) (kext and menu bar app to set the charge limit from macOS). The EFI here includes kext 1.0.0, which sets the limit only; fans, temperatures, performance mode and Fn lock need 1.1, to be built from its source. The app is built from that repository |
| Real battery percentage | Separate project: [PercentualeReale](https://github.com/alessandroamodei90-code/PercentualeReale) (kext that stops macOS stretching the battery percentage). The EFI here includes it |
| `SMCBatteryManager-fix/` | Why macOS could show 1% battery for a few seconds, and the one-byte patch used in the EFI here |
| `SSDT-sorgenti/` | `.dsl` sources of every SSDT in use, to open with MaciASL |
| `WhateverXe-D16/` | **Experimental.** Own WhateverXe 0.8.7 build with HDMI picture and sound: kext, patch, what was tested and known limits. Not used by `EFI/` |
| `Note/` | A feature request prepared for WhateverXe (brightness transitions). Superseded by the SmoothBacklight plugin, kept for reference |

**Sensori and Trasferimento file Android** build with the Xcode Command Line Tools alone. With the full Xcode they also get
the layered macOS 26 icon and the Shortcuts actions, which macOS runs only if the app is signed with an "Apple Development"
certificate (a free Apple ID is enough). The steps are in the [SogliaBatteria README](https://github.com/alessandroamodei90-code/SogliaBatteria#shortcuts-siri-and-spotlight);
the build scripts find the certificate by themselves. A signed app carries the certificate's name: to share a copy, build
it with `SIGN_IDENTITY=-`. The copy actions were tested with a simulated phone only.

The `config_*_prima_del_*.plist` files in TurboHWP and MicrofonoDMIC are configs saved before each change ("prima del" = "before"); they have no serials either.

## Boot args in use

```
keepsyms=1 -allow3d -igfxdvmt -disablegfxfirmware -btleadv ctrsmt=full
-wex-s0-csb-resync -wex-d13-dc9-pwroff
-s0ixgpureset -s0ixpwrbtnwake -s0ixwifipm -s0ixlpssd3 -s0ixacnortc -s0ixecwake -s0ixclkpm -s0ixhdapm -s0ixtpmidle
alcid=170 lilucpu=16 -tgldmicadlsvc -gxfpwrite
```

`-gxfpwrite` lets GXFP5130.kext write to the sensor (needed by the fingerprint daemon); without it the kext is read-only.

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

**Audio** – Works through **HDAUniversal** (Olarila) installed in `/Library/Extensions`. There is no AppleALC in this EFI, so the
`alcid=170` boot arg left in the config has no effect.

**Internal microphone** – It's a DMIC wired to the Intel SST DSP, not to the codec: it needs TGLDmic (see `MicrofonoDMIC/`) with the `-tgldmicadlsvc` boot arg.

**USB** – Map made with USBToolBox, now `USBMap.kext` + `XHCI-unsupported.kext`. UTBDefault is no longer needed.

**Brightness** – SSDT-PNLF (`_UID 19`), SSDT-BRT-EC, **BarraLuminosita.kext** and **SmoothBacklight.kext**. Changed on 28 December.
- *Keys (SSDT-BRT-EC).* The EC queries of Fn+F1/F2 (`_Q0A/_Q0B`) go straight to VoodooPS2 as key presses, on macOS only. It needs
  the `_Q0A/_Q0B → XQ0A/XQ0B` renames. It replaces SSDT-BRT-DOS and BrightnessKeys.kext: with those two the brightness bar also
  bounced while dragging the slider. They were removed together, so which one did it, and how, is not known.
- *Bar that bounces after a key press (BarraLuminosita 1.0.0).* macOS itself splits each press into 10 small steps and sends 10
  notifications; here they arrived shuffled, and the bar stopped on the last one received (wrong in 142 of 149 recorded presses).
  The kext changes one byte of CoreBrightness in memory, so there is one notification per press. Cause and fix were found by
  [hatsn71](https://github.com/hatsn71/hackintosh-radeon-610m). Source and details: [`BarraLuminosita/`](BarraLuminosita/README.md).
  Disable it with `-barraoff`.
- *Smooth transitions (SmoothBacklight 1.6.0).* With one notification per press the light would jump; this Lilu plugin makes it glide.
  It only patches the TGL framebuffer's `bklt` call, after checking the bytes are the expected ones. Since 1.6.0 the levels are
  exactly those of macOS, so **with the bar at zero the screen is black**: press the brightness-up key to light it again.
  Source and tests: [SmoothBacklight](https://github.com/alessandroamodei90-code/SmoothBacklight). Disable it with `-smbloff`.
- In use on the author's laptop with the experimental WhateverXe 0.8.7 of `WhateverXe-D16/`. The exact set in `EFI/`
  (these files with WhateverXe 0.8.6) has not been booted. Sleep and wake with the final versions are still to be checked.

**ACPI: compared with the original BIOS** – Every SSDT and patch was compared with the BIOS's original tables
(DSDT and SSDT 1–18), to keep only what is really needed. ACPI patches went from 6 to **just one** (`_OSI → XOSI`); the three battery renames for SSDT-BATT and the two for the brightness keys were added later.

| Removed | Why |
|---|---|
| SSDT-GPI0 + `_STA` rename | The BIOS already enables the GPIO (`GPHD = 0`, name `INTC1055`); VoodooGPIO works without it |
| `PNLF → XNLF` rename | In the DSDT, `PNLF` is a variable belonging to something else, not the display |
| SSDT-BRT-DOS + BrightnessKeys.kext | Replaced by SSDT-BRT-EC and its two renames: the brightness bar bounced while dragging |
| SSDT-PEPFWD | Not needed: `PEPD` is already visible to macOS |
| SSDT-ALSD + `_STA` rename | The light sensor always returns 60138 lux (a BIOS filler value), so auto-brightness can't work |
| SSDT-TPXX-I2C0 | Old trackpad variant, already disabled |

Kept on purpose: **XOSI**, because the BIOS sets `OSYS` in `PC00._INI` and uses it right away to set up the trackpad
(`TPD0._INI`), so setting it later wouldn't help; **SSDT-TPXX-I2C0-GPIO**, because the BIOS trackpad (`TPD0`, `BLTP7840`)
sits under `PC00`, not under `I2C0` where VoodooI2C looks for it.

**Battery reading (SSDT-BATT)** – The battery sometimes disappeared at boot and the laptop looked plugged in. Apple's
`AppleACPIEC` refuses EC reads wider than 8 bits; ECEnabler fixes that with a hook, but on this laptop the hook was sometimes
missing although the kext was loaded (why exactly is not known). **SSDT-BATT** replaces it: it rewrites the three BIOS
battery methods (`_BIX`, `_BST`, `ECBM`) so that every value is read one byte at a time, using three ACPI renames, and only on
macOS. It does not depend on the macOS version. It is written for **BIOS 1.13**: after a BIOS update, turn ECEnabler back on
and check the tables again. ECEnabler.kext is still in the EFI, disabled.

**EC wait at boot** – Kernel patch `AppleACPIEC: no SCI wait for IBF`: an interrupt that never comes on this EC cost one second
(longest EC wait from 1001 ms to 2 ms). It is specific to 26.7.5 / 25G450; on another build it simply does not apply.
The older `skip IBF SCI wait after first timeout` patch is kept, disabled.

**CPU** – CpuTopologyRebuild (`ctrsmt=full`), "force HT enabled" patch, `lilucpu=16`, TurboHWP.kext (with 0.1.3, to be built from source, the turbo follows the performance mode switch of the Soglia Batteria app).

**Battery charge limit** – SogliaBatteria.kext calls the BIOS method behind the Huawei WMI interface (`\_SB.WMI1`, `WMAA`) to
read and set the charge thresholds; a menu bar app offers the presets. At boot it only reads. Version 1.1 also reads fans and temperatures and
switches performance mode and Fn lock. Details: [SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria).

**Momentary 1% battery** – SMCBatteryManager 1.3.8 clears its values for a few milliseconds when the battery becomes full or starts
discharging; if macOS reads them right then, it shows 1%. The EFI has the official RELEASE build with one byte changed. Details
and side effect: [SMCBatteryManager-fix](SMCBatteryManager-fix/README.md).

**Fingerprint reader** – The Goodix GXFP5130 is not a USB device: it talks through the EC's eSPI mailbox. GXFP5130.kext
drives that mailbox, and SSDT-GXFP exposes the sensor's three GPIOs (interrupt, write-done, read-done); on top of them runs
[gxfpmoc](https://github.com/Void755/gxfpmoc) by Void755, ported to macOS. It unlocks `sudo` (PAM) and the lock screen,
and the Impronta app adds or removes fingers. **macOS and Windows share the same sensor key**, so Windows Hello keeps
working in dual boot. Administrator dialogs, the login screen and waking with a touch are optional extras; touch wake needs kext
0.2.0, while the EFI here still has 0.1.1. Details, scripts and credits: [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS).

## Current status

- macOS boot: about **30 seconds** (previously about 2 minutes).
- Dual boot: **Windows shows up in the OpenCore menu** and boots normally.
- Fingerprint: `sudo` and the lock screen with the finger on macOS, Windows Hello on Windows, same sensor key.
- Sleep: deep S0i3.0, about 0.4%/h, tested for a whole night on battery (details above).
- Brightness: keys and slider with smooth transitions, and the bar no longer bounces. Simplified ACPI: 15 SSDTs (13 + SSDT-GXFP for the fingerprint reader + SSDT-BATT for the battery) and six ACPI patches (`_OSI → XOSI`, three battery renames, two brightness key renames).
- Battery charge limit: set from macOS (70%, 80%, 100% or custom), kept across a restart. Still set after lid sleep.
- Lilu, VirtualSMC, SMCProcessor and SMCBatteryManager are now RELEASE builds (they were DEBUG), same versions.
- Battery: read through SSDT-BATT with ECEnabler off; checked after boot and after lid sleep with the charger unplugged (one day of testing). Windows not checked with this change.
- Configuration updated on 28 December 2026 (brightness only; the rest is from 22 December).

## Known issues

- Light sensor: effectively missing (see the ACPI section), so no auto-brightness.
- The trackpad can't wake the laptop from deep sleep: use the space bar or open the lid.
- WhateverXe: of the official builds only **0.8.6** is stable here. 0.8.7 leaves the screen black after the display turns off, 0.9.0 freezes.
  An experimental 0.8.7 build made for this laptop, with HDMI picture and sound, is in [`WhateverXe-D16/`](WhateverXe-D16/README.md). It has been in use since 28 December.
- AirPlay mirroring: with that experimental build the picture stayed frozen on one Samsung TV; cause not known.
- AirDrop: off with the kexts in this EFI, because ForbiddenItlwm 0.7.0 does not recognise 26.7.5. With
  [ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm) 0.8.0-alpha.2 and BTLEAdvFixup 0.9.15 (not included here) it works in both directions
  on this laptop, in use since 25 December. The cost: Wi-Fi replies are slower (router ping about 16-19 ms, against 9-12 ms with AirDrop's interface down).
- Trackpad: rarely it freezes during use. Fixes were proposed to VoodooI2CHID (pull requests
  [96](https://github.com/VoodooI2C/VoodooI2CHID/pull/96) and [97](https://github.com/VoodooI2C/VoodooI2CHID/pull/97), closed without being merged); they are not in this EFI.
- Never load `IntelBTPatcher` together with `BTLEAdvFixup`: they hook the same functions and Lilu panics at boot.
- macOS updates: the incremental package fails here (`bluetoothd does not verify`); the full package offered next installs.
- Login screen showing the default wallpaper: `/var/db/Wallpapers` was not readable by the login window. Fix:
  `sudo chmod -R +a "_securityagent allow read,execute,readattr,readextattr,readsecurity,file_inherit,directory_inherit" /var/db/Wallpapers`
- Green stripes on the default `DefaultAerial.heic` wallpaper: a graphics driver bug; use another picture.
- Seen once in 26 boots: the trackpad was not detected. A restart fixed it.

### Messages you can ignore

- `ISH not managed` in the S0ixStandby app: this laptop has no Intel sensor hub to manage.
- `IOVersatile failed to load` in the kernel log: an Apple Silicon driver that is an empty shell on Intel; it only tries at boot.
- `shutdownStall` reports: only system processes, shutdown takes a couple of seconds more.

## Installing from scratch

1. BIOS: disable Secure Boot.
2. Copy `EFI/` to the EFI partition (a USB stick to test first, then the internal disk). Two Apple drivers are left out because they may not
   be shared. APFS disks are handled by OpenCore itself (`EnableJumpstart`, on in this config). To boot a macOS installer
   (HFS+), add `HfsPlus.efi` and enable it: see [LICENSES](LICENSES/README.md#not-included-apples-file-system-drivers). This variant has not been tested on the laptop yet.
3. Put your own SMBIOS data back in `config.plist` (GenSMBIOS, MacBookPro16,2).
4. After installing: the [WhateverXe-Graphics](https://github.com/b00t0x/WhateverXe-Graphics) package for graphics, Olarila's HDAUniversal.kext
   in `/Library/Extensions` for audio, and `MicrofonoDMIC/installa.sh` for the microphone.
5. Fingerprint: follow [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS) (build, enroll, `sudo`, lock screen, sharing the key with Windows).
6. Battery charge limit: build the Soglia Batteria app from [SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria) (`./app/build.sh`).
7. For Windows: see `DriverWindows/LEGGIMI.txt`.

## Credits

This project is built almost entirely on other people's work. Thanks to every developer listed here.
All their software keeps its own license: texts and source links are in [LICENSES](LICENSES/README.md).

### Bootloader and core

| Component | Author | Used for |
|---|---|---|
| [OpenCore](https://github.com/acidanthera/OpenCorePkg) (OpenCore, OpenRuntime, OpenCanopy, ResetNvramEntry) | Acidanthera | Bootloader, boot menu |
| [OcBinaryData](https://github.com/acidanthera/OcBinaryData) (themes) | Acidanthera | Boot menu resources (its HfsPlus.efi is not included) |
| [Lilu](https://github.com/acidanthera/Lilu) | vit9696, Acidanthera | Patching framework used by most kexts |
| [VirtualSMC](https://github.com/acidanthera/VirtualSMC) + SMCProcessor, SMCBatteryManager | vit9696, usrsse2, Acidanthera | SMC emulation, CPU sensors, battery (SMCBatteryManager has a one-byte change, see `SMCBatteryManager-fix/`) |
| [RestrictEvents](https://github.com/acidanthera/RestrictEvents) | vit9696, Acidanthera | System fixes |
| [NVMeFix](https://github.com/acidanthera/NVMeFix) | Acidanthera | NVMe power management |
| AMFIPass, distributed with [OpenCore Legacy Patcher](https://github.com/dortania/OpenCore-Legacy-Patcher) | Dhinak G | AMFI compatibility |

### Graphics and display

| Component | Author | Used for |
|---|---|---|
| [WhateverXe](https://github.com/b00t0x/WhateverXe) 0.8.6 | b00t0x and contributors | Intel Xe / Alder Lake graphics |
| [WhateverXe-Graphics](https://github.com/b00t0x/WhateverXe-Graphics) 0.4.6 | b00t0x | System-side graphics package |
| [WhateverGreen](https://github.com/acidanthera/WhateverGreen) | Acidanthera | The backlight smoother that inspired SmoothBacklight |
| [hackintosh-radeon-610m](https://github.com/hatsn71/hackintosh-radeon-610m) (GPL-2.0) | hatsn71 | Cause and one-byte fix of the bouncing brightness bar, used in BarraLuminosita |
| [BrightnessKeys](https://github.com/acidanthera/BrightnessKeys) | Acidanthera | Brightness keys until 28 December 2026, no longer included |

### CPU and power

| Component | Author | Used for |
|---|---|---|
| [CpuTopologyRebuild](https://github.com/b00t0x/CpuTopologyRebuild) | b00t0x | Hybrid P/E core topology |
| [IntelHybridCores](https://github.com/rodgod-rr/IntelHybridCores) (MIT) | Rodrigo Lacerda Rangel Santos (rodgod-rr), fork by hchyhchyxh | Base of the HWP code in TurboHWP |
| [S0ixStandby](https://github.com/labrouss/S0ixStandby) (BSD-3-Clause) | labrouss | S0ix sleep; SSDT-DEEPIDLE and SSDT-LIDWAKE come from it |
| DeepIdleInputWake | [agostino64](https://github.com/agostino64), based on `kern_g15_kbdwake.cpp` by rodgod-rr (WhateverXe #80) | Keyboard wake from Deep Idle |
| [ECEnabler](https://github.com/averycblack/ECEnabler) | 1Revenger1 (averycblack) | Embedded controller access (now disabled, replaced by SSDT-BATT) |

### Input, USB, storage

| Component | Author | Used for |
|---|---|---|
| [VoodooI2C](https://github.com/VoodooI2C/VoodooI2C) + [VoodooI2CHID](https://github.com/VoodooI2C/VoodooI2CHID) | Alexandre Daoud and the VoodooI2C team | I2C trackpad |
| [VoodooGPIO](https://github.com/VoodooI2C/VoodooGPIO) | CoolStar | GPIO interrupts for the trackpad |
| [VoodooPS2](https://github.com/acidanthera/VoodooPS2) + [VoodooInput](https://github.com/acidanthera/VoodooInput) | Acidanthera, Kishor Prins and contributors | Keyboard, gestures |
| [USBToolBox](https://github.com/USBToolBox/tool) | Dhinak G | Making USBMap.kext |
| XHCI-unsupported ([OS-X-USB-Inject-All](https://github.com/RehabMan/OS-X-USB-Inject-All)) | RehabMan | USB controller support |

### Wi-Fi and Bluetooth

| Component | Author | Used for |
|---|---|---|
| [itlwm](https://github.com/OpenIntelWireless/itlwm) | zxystd and OpenIntelWireless | Intel Wi-Fi driver |
| [IntelBluetoothFirmware](https://github.com/OpenIntelWireless/IntelBluetoothFirmware) | zxystd and OpenIntelWireless | Intel Bluetooth |
| [ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm) (GPL-2.0) | retropineaple, based on AirportItlwm for Tahoe by [laobamac](https://github.com/laobamac) and on itlwm | Wi-Fi with AirDrop (AWDL) |
| BTLEAdvFixup (GPL-3.0) | [retropineaple](https://github.com/retropineaple) | Bluetooth LE advertising |
| BlueToolFixup ([BrcmPatchRAM](https://github.com/acidanthera/BrcmPatchRAM)) | Acidanthera | Bluetooth stack fixes |

### Audio and microphone

| Component | Author | Used for |
|---|---|---|
| [TGLDmic](https://github.com/labrouss/TGLDmic) (BSD-3-Clause) | labrouss and contributors | Internal DMIC microphone |
| [TGLDmic-Enhanced](https://github.com/rodrigosalesf/TGLDmic-Enhanced) | rodrigosalesf | Version adapted here for the MateBook (`MicrofonoDMIC/`) |
| [Sound Open Firmware](https://github.com/thesofproject/sof-bin), [LatSOFAudio](https://github.com/shubhambanekar/LatSOFAudio) | SOF project and Intel; shubhambanekar | DSP firmware and research TGLDmic builds on |
| HDAUniversal | Olarila | Audio (in `/Library/Extensions`) |

### ACPI and tools

| Tool | Author | Used for |
|---|---|---|
| [OpCore Simplify](https://github.com/lzhoang2801/OpCore-Simplify) | lzhoang2801 | Generating the base SSDTs (OEM ID `ZPSS`) |
| [SSDTTime](https://github.com/corpnewt/SSDTTime) | CorpNewt | SSDT-XOSI (OEM ID `CORP`) |
| [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS), [ProperTree](https://github.com/corpnewt/ProperTree) | CorpNewt | SMBIOS data, editing config.plist |
| [MaciASL](https://github.com/acidanthera/MaciASL), [ACPICA iasl](https://github.com/acpica/acpica) | Acidanthera; Intel and the ACPICA project | Reading and compiling ACPI tables |
| [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK) | Acidanthera | Building TurboHWP, SmoothBacklight and BarraLuminosita |
| [Ventoy](https://github.com/ventoy/Ventoy) | longpanda | USB stick for installing Windows |

### Made for this project

SmoothBacklight, BarraLuminosita, SSDT-BRT-EC, SSDT-BATT, PercentualeReale, SSDT-TPXX-I2C0-GPIO, TurboHWP, SogliaBatteria, USBMap.kext, the Sensori app, the Trasferimento file Android app and the Impronta fingerprint stack were written
or adapted for this laptop. Much of that code, and the comparison of the SSDTs with the original BIOS tables,
was done with the help of Claude (Anthropic).

If your work is used here and is missing or credited wrongly, please open an issue and it will be fixed.
