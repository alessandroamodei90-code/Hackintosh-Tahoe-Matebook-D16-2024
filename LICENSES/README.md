# Licences of the software in `EFI/`

Every component keeps its own licence. This folder holds the licence texts that must travel with the compiled files, and says
where the source is. A link without a version means that no tag for that exact version was found on 31 December 2026: look
in the history of that repository.

| Component | Version | Licence | Text | Source |
|---|---|---|---|---|
| OpenCore, OpenRuntime, OpenCanopy, ResetNvramEntry (`BOOTx64.efi`, `OpenCore.efi`, `Drivers/`) | 1.0.9, build of 2026-11-10 | BSD-3-Clause | [OpenCore.txt](OpenCore.txt) | [acidanthera/OpenCorePkg](https://github.com/acidanthera/OpenCorePkg) |
| Boot menu images, fonts and labels (`Resources/`) | - | **none stated** | - | [acidanthera/OcBinaryData](https://github.com/acidanthera/OcBinaryData) |
| Lilu, with Capstone and HDE | 1.7.2 | BSD-3-Clause; BSD; BSD | [Lilu.txt](Lilu.txt), [Lilu-capstone.txt](Lilu-capstone.txt), [Lilu-capstone-LLVM.txt](Lilu-capstone-LLVM.txt), [Lilu-hde.txt](Lilu-hde.txt) | [acidanthera/Lilu 1.7.2](https://github.com/acidanthera/Lilu/tree/1.7.2) |
| VirtualSMC, SMCProcessor, SMCBatteryManager (one byte changed, see `SMCBatteryManager-fix/`) | 1.3.8 | BSD-3-Clause | [VirtualSMC.txt](VirtualSMC.txt) | [acidanthera/VirtualSMC 1.3.8](https://github.com/acidanthera/VirtualSMC/tree/1.3.8) |
| NVMeFix | 1.1.4 | BSD-3-Clause, with GPL-2.0 parts from the Linux kernel | [NVMeFix.txt](NVMeFix.txt) | [acidanthera/NVMeFix](https://github.com/acidanthera/NVMeFix) |
| RestrictEvents | 1.1.7 | BSD-3-Clause | [RestrictEvents.txt](RestrictEvents.txt) | [acidanthera/RestrictEvents](https://github.com/acidanthera/RestrictEvents) |
| BlueToolFixup | 2.7.5 | GPL-2.0-or-later | [GPL-2.0.txt](GPL-2.0.txt) | [acidanthera/BrcmPatchRAM](https://github.com/acidanthera/BrcmPatchRAM) |
| VoodooPS2Controller, Keyboard, Mouse, Trackpad | 2.3.8 | APSL-2.0 | [VoodooPS2-APSL-2.0.txt](VoodooPS2-APSL-2.0.txt) | [acidanthera/VoodooPS2](https://github.com/acidanthera/VoodooPS2) |
| VoodooInput | 1.1.7 | GPL-2.0-or-later | [GPL-2.0.txt](GPL-2.0.txt) | [acidanthera/VoodooInput](https://github.com/acidanthera/VoodooInput) |
| VoodooI2C, VoodooI2CServices | 2.9.1 | GPL-3.0 | [GPL-3.0.txt](GPL-3.0.txt) | [VoodooI2C/VoodooI2C v2.9.1](https://github.com/VoodooI2C/VoodooI2C/tree/v2.9.1) |
| VoodooGPIO | 1.1 | GPL-3.0 | [GPL-3.0.txt](GPL-3.0.txt) | [VoodooI2C/VoodooGPIO](https://github.com/VoodooI2C/VoodooGPIO) |
| VoodooI2CHID | 1.0 | **no licence file** in its repository; released as part of VoodooI2C, which is GPL-3.0 | [GPL-3.0.txt](GPL-3.0.txt) | [VoodooI2C/VoodooI2CHID](https://github.com/VoodooI2C/VoodooI2CHID) |
| ForbiddenItlwm, with Intel Wi-Fi firmware | 0.7.0 | GPL-2.0; Intel firmware licence | [GPL-2.0.txt](GPL-2.0.txt), [Intel-WiFi-firmware.txt](Intel-WiFi-firmware.txt) | [retropineaple/ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm) |
| BTLEAdvFixup | 0.9.13 | GPL-3.0-only | [GPL-3.0.txt](GPL-3.0.txt) | [retropineaple/ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm/tree/HEAD/BTLEAdvFixup) |
| IntelBluetoothFirmware, with Intel Bluetooth firmware | 2.5.3 | GPL-3.0; Intel firmware licence | [GPL-3.0.txt](GPL-3.0.txt), [Intel-Bluetooth-firmware.txt](Intel-Bluetooth-firmware.txt) | [OpenIntelWireless/IntelBluetoothFirmware](https://github.com/OpenIntelWireless/IntelBluetoothFirmware) |
| WhateverXe | 0.8.6 | BSD-3-Clause | [WhateverXe.txt](WhateverXe.txt) | [b00t0x/WhateverXe 0.8.6](https://github.com/b00t0x/WhateverXe/tree/0.8.6) |
| CpuTopologyRebuild | 2.0.2 | BSD-3-Clause | [CpuTopologyRebuild.txt](CpuTopologyRebuild.txt) | [b00t0x/CpuTopologyRebuild 2.0.2](https://github.com/b00t0x/CpuTopologyRebuild/tree/2.0.2) |
| S0ixStandby; SSDT-DEEPIDLE, SSDT-LIDWAKE | 0.10.8 | BSD-3-Clause | [S0ixStandby.txt](S0ixStandby.txt) | [labrouss/S0ixStandby v0.10.8](https://github.com/labrouss/S0ixStandby/tree/v0.10.8) |
| DeepIdleInputWake | 1.1.1 | BSD-3-Clause | [S0ixStandby.txt](S0ixStandby.txt), [WhateverXe.txt](WhateverXe.txt), also inside the kext | [labrouss/S0ixStandby](https://github.com/labrouss/S0ixStandby) |
| TGLDmic, with Intel SOF firmware | 0.5.5 | BSD-3-Clause; SOF firmware licence | [TGLDmic.txt](TGLDmic.txt), [Intel-SOF-firmware.txt](Intel-SOF-firmware.txt) | [`MicrofonoDMIC/src/`](../MicrofonoDMIC/src/) |
| TurboHWP | 0.1.1 | MIT | [TurboHWP.txt](TurboHWP.txt) | [`TurboHWP/`](../TurboHWP/) |
| BarraLuminosita | 1.0.0 | GPL-2.0-only (Lilu's `plugin_start.cpp`: BSD-3-Clause) | [GPL-2.0.txt](GPL-2.0.txt), [Lilu.txt](Lilu.txt) | [`BarraLuminosita/`](../BarraLuminosita/) |
| GXFP5130 | 0.1.1 | GPL-2.0-only | [GPL-2.0.txt](GPL-2.0.txt) | [alessandroamodei90-code/GXFP5130-macOS v1.0.0](https://github.com/alessandroamodei90-code/GXFP5130-macOS/tree/v1.0.0) |
| SmoothBacklight | 1.6.0 | MIT (Lilu's `plugin_start.cpp`: BSD-3-Clause) | [MIT-own-kexts.txt](MIT-own-kexts.txt), [Lilu.txt](Lilu.txt) | [alessandroamodei90-code/SmoothBacklight](https://github.com/alessandroamodei90-code/SmoothBacklight) |
| SogliaBatteria, PercentualeReale | 1.0.0 | MIT | [MIT-own-kexts.txt](MIT-own-kexts.txt) | [alessandroamodei90-code/SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria), [alessandroamodei90-code/PercentualeReale](https://github.com/alessandroamodei90-code/PercentualeReale) |
| XHCI-unsupported | 0.9.2 | GPL-2.0-or-later | [GPL-2.0.txt](GPL-2.0.txt) | [RehabMan/OS-X-USB-Inject-All](https://github.com/RehabMan/OS-X-USB-Inject-All) |
| USBMap (no code, only a port list made with USBToolBox) | 2.0 | MIT | [MIT-own-kexts.txt](MIT-own-kexts.txt) | this repository |
| AMFIPass | 1.4.1 | **unclear**: no public source or licence of its own found; distributed with OpenCore Legacy Patcher, whose licence is given here | [OpenCore-Legacy-Patcher.txt](OpenCore-Legacy-Patcher.txt) | [dortania/OpenCore-Legacy-Patcher](https://github.com/dortania/OpenCore-Legacy-Patcher) |
| ECEnabler (disabled in `config.plist`) | 1.0.6 | **none stated** | - | [averycblack/ECEnabler 1.0.6](https://github.com/averycblack/ECEnabler/tree/1.0.6) |
| Base SSDTs from OpCore Simplify; SSDT-XOSI from SSDTTime | - | BSD-3-Clause; MIT | [OpCore-Simplify.txt](OpCore-Simplify.txt), [SSDTTime.txt](SSDTTime.txt) | [lzhoang2801/OpCore-Simplify](https://github.com/lzhoang2801/OpCore-Simplify), [corpnewt/SSDTTime](https://github.com/corpnewt/SSDTTime) |

The `config_*_prima_del_*.plist` files kept as history in `TurboHWP/` and `MicrofonoDMIC/` still name the two Apple drivers below.

Other folders carry their own licence file: `BarraLuminosita/`, `MicrofonoDMIC/src/`, `TurboHWP/`, `WhateverXe-D16/`.

## Not included: Apple's file system drivers

`apfs_aligned.efi` and `HfsPlus.efi` are Apple software with no licence that allows sharing them, so they are not here.

- **APFS** (needed to see macOS): OpenCore loads the driver from the macOS disk itself, with `UEFI > APFS > EnableJumpstart`,
  which is on in this `config.plist`.
- **HFS+** (needed only for macOS installers made with `createinstallmedia` and other HFS+ disks): put `HfsPlus.efi` from
  [OcBinaryData](https://github.com/acidanthera/OcBinaryData/tree/master/Drivers) in `EFI/OC/Drivers/` and set its entry in `UEFI > Drivers` to
  `Enabled`. The open source `OpenHfsPlus.efi` from OpenCorePkg is an alternative, not tried here.

**Not tested yet:** the laptop this EFI comes from still boots with both files. Try this configuration from a USB stick first.

If a licence here is wrong or missing, please open an issue and it will be fixed.
