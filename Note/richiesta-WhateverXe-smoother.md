# Richiesta per github.com/b00t0x/WhateverXe

Apri https://github.com/b00t0x/WhateverXe/issues/new/choose → **Bug report or feature request**,
poi copia ogni blocco nel campo con lo stesso nome.

---

**Title**

Feature request: smooth backlight transitions on Alder Lake-H eDP (equivalent of WhateverGreen `-igfxbls` / `enable-backlight-smoother`)

**Pre-submission check**

☑ (spunta la casella)

**CPU model**

Intel Core i5-12450H

**macOS version**

macOS 26.7.4 (25G429)

**WhateverXe version**

0.8.6

**WhateverXe Graphics version**

0.4.6

**Computer model or motherboard**

Huawei laptop (PCI subsystem 19E5:3E73) — SMBIOS MacBookPro16,2

**iGPU device ID**

0x46A3 (revision 0x0C)

**Graphics installation method**

Standard pkg

**Display configuration**

```
Internal display: 1920x1200 eDP, CSOT panel (EDID vendor 0x0E6F, product 0x162D), PCH PWM backlight
External display: none while testing
SSDT-PNLF: \_SB.PC00.GFX0.PNLF, _UID 19
Brightness keys: EC _Q0A/_Q0B → BrightnessKeys.kext
```

**Request or symptoms**

```
Expected behavior:
Pressing a brightness key fades the internal panel to the next level, as on a real Mac and as WhateverGreen's backlight smoother does on Ice Lake and later (-igfxbls / enable-backlight-smoother).

Observed behavior:
Every brightness key press changes the backlight in one visible jump. Brightness control itself works: the Control Center slider is smooth because it sends many small values, and the OSD follows the keys correctly.

Requested change:
An optional backlight smoother in WhateverXe (boot-arg or iGPU property) that interpolates the PWM duty over time when macOS sets a new backlight level. I could not find an equivalent option in the README or in the 0.8.6 binary.
```

**Steps to reproduce**

```
1. Boot with WhateverXe and SSDT-PNLF (_UID 19).
2. Press brightness up or down with the keyboard.
3. The panel jumps to the new level instead of fading.
Frequency: every time
```

**Regression / last working version**

```
Not a regression: brightness transitions have never been smooth with WhateverXe on this machine.
```

**Logs and attachments**

```
`log stream` on corebrightnessd while pressing brightness up once. Each key press is one 1/16 step (0.0625),
written as 10 sub-steps, all within ~15 ms, so the fade is not spread over time:

21:10:57.438 DisplayServicesBrightness 0.819
21:10:57.439 DisplayServicesBrightness 0.825
21:10:57.441 DisplayServicesBrightness 0.831
21:10:57.443 DisplayServicesBrightness 0.838
21:10:57.444 DisplayServicesBrightness 0.844
21:10:57.446 DisplayServicesBrightness 0.850
21:10:57.448 DisplayServicesBrightness 0.856
21:10:57.449 DisplayServicesBrightness 0.863
21:10:57.450 DisplayServicesBrightness 0.869
21:10:57.452 DisplayServicesBrightness 0.875   (step done in ~14 ms)

AppleBacklightDisplay IODisplayParameters:
  linear-brightness  min 0  max 65403
  fade-time1 = 500, fade-time2 = 4000, fade-time3 = 500, fade-style = 0

Framebuffer messages at every boot (possibly unrelated):
  [IGFB][ERROR][DISPLAY] EFI using a different backlight frequency
  [IGFB][ERROR][DISPLAY] FB0: Flip called without enabling VBL
```
