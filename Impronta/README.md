<p align="center"><img src="app/Icona/icona-1024.png" width="160" alt="Impronta icon"></p>

# Impronta – fingerprint reader on macOS (Goodix GXFP5130)

The MateBook D16 2024 has a Goodix **GXFP5130** fingerprint sensor in the power button. This folder makes it work on
macOS Tahoe for **`sudo`** and for **unlocking the lock screen**, plus a small app to manage it.

It is **not Touch ID**: there is no Secure Enclave, so Apple Pay, keychain Touch ID prompts and the login window after
a restart still need the password. The password always keeps working.

Italian version: [README.it.md](README.it.md). Script and folder names are in Italian.

## How it works

```
power button ── EC eSPI mailbox ── GXFP5130.kext ── gxfp_fp daemon (root) ──┬── pam_gxfp.so   (sudo)
                (MMIO 0xFE800000)   + SSDT-GXFP     TLS-PSK, capture,       ├── gxfp-agent    (lock screen)
                                    (GPIO methods)  matching, templates     └── Impronta.app  (status, fingers)
```

| Piece | Folder | What it does |
|---|---|---|
| `GXFP5130.kext` | `kext/` | Root-only bridge to the sensor's EC mailbox: read window, write frame, read/write-done pulses, wait for IRQ. Writes only with boot-arg `-gxfpwrite`. No sensor logic in the kernel |
| `SSDT-GXFP.aml` | `acpi/` | Adds `GFIR/GFWD/GFRD/...` under `\_SB.SPBA`: macOS only lets a kext evaluate methods under its own device, so they wrap `\_SB.GGIV/SGOV/GGOV` for the three sensor pads |
| gxfpmoc for macOS | `gxfpmoc/` | [Void755/gxfpmoc](https://github.com/Void755/gxfpmoc) (protocol, TLS-PSK, image decoding) with the Linux `/dev/gxfp` transport replaced by `src/io/dev_iokit.c` |
| `gxfp_fp` | `match/` | Enroll / verify tool and the **daemon** (`gxfp_fp daemon`, LaunchDaemon `local.gxfpd`). Matching: FAST/BRIEF/RANSAC "sigfm" from MateBookFP. Learns clear matches (up to 24 extra views per finger) |
| `pam_gxfp.so` | `pam/` | `auth sufficient` module in `/etc/pam.d/sudo_local`: 3 presses or 10 s, then the password. Skipped over SSH |
| `gxfp-agent` | `agent/` | LaunchAgent: on the lock screen, after a match, types the login password stored in the **System keychain** (root only). Needs Accessibility permission |
| `Impronta.app` | `app/` | Status of reader/daemon/sudo/unlock, update the stored password, add or remove fingers (30 guided presses) |
| `gxfpctl` | `tools/` | Low-level diagnostics (kext info, mailbox peek, IRQ, version command) |

## Install

```bash
./scarica-dipendenze.sh        # mbedTLS 3.6.8 (sha256 checked) and MacKernelSDK into terzi/
./compila-tutto.sh             # everything into build/ (needs MaciASL's iasl for the SSDT)
```

1. **OpenCore**: add `build/GXFP5130.kext` (Kernel > Add, MinKernel 25.0.0), `build/SSDT-GXFP.aml` (ACPI > Add) and
   boot-arg `-gxfpwrite`. `efi-interna.sh` does it on the internal EFI with a backup (`--annulla` undoes it);
   `prova-chiavetta.sh` does the same on a USB stick for testing first. The sensor must be enabled in the BIOS.
2. **Sensor key**: the factory TLS key is sealed by Windows (DPAPI) and cannot be read on macOS, so a new one is written
   to the sensor: `sudo ./nuova-chiave.sh` (backs up the original blobs first, refuses to overwrite an existing key),
   then `sudo ./verifica-chiave.sh`.
3. **Enroll** a finger: `sudo build/gxfp_fp enroll <user>-indice 30` (later fingers from the app).
4. **sudo**: `sudo ./installa-sudo.sh` (daemon + PAM; `disinstalla` removes everything).
5. **Lock screen**: `sudo ./sblocco.sh attiva`, then allow `/usr/local/bin/gxfp-agent` in
   System Settings > Privacy & Security > Accessibility (`disattiva` removes it and the stored password).
6. **App**: `app/build.sh` builds `Impronta.app` and moves it to /Applications.

Fingerprint templates, raw images and the key stay in `/var/db/gxfp` (root, 0700) and are never part of the repo
(see `.gitignore`).

## Things learned the hard way

- **Sensor stuck in `locked`** after a failed TLS handshake: only the MCU-state query answers. The fix is the same
  recovery the Linux driver runs after every error (power notify, TLS unlock, MCU reset); the daemon does it
  automatically, `sblocca-sensore.sh` does it by hand.
- **The key is not lost at power-off.** The sensor keeps one key. When it did not match, Windows had just started:
  the Goodix driver cannot open a block written by macOS, so it generates a new key and writes it to the sensor
  (`C:\ProgramData\Goodix\Goodix_Cache.bin` changes at that moment). macOS then re-uploaded its own, and so on.
- **Windows dual boot, shared key**: macOS uses the Windows key, so neither system rewrites it.
  1. On macOS: `sudo ./prepara-windows.sh` (pauses the automatic re-upload), then boot Windows and use Windows Hello
     once (re-enroll if asked).
  2. On Windows: `windows/estrai-chiave.ps1` (PowerShell, same logic as gxfpmoc `unseal_bb010002.py`) writes
     `psk_windows.bin` and a copy of `Goodix_Cache.bin` next to itself, e.g. on a USB stick both systems read.
  3. On macOS: `sudo ./importa-chiave-windows.sh <folder>` tests the key read-only, installs it only if TLS works,
     keeps the macOS key aside and deletes `psk_windows.bin` from the stick.
  After a warm reboot from macOS the Windows driver once needed `pnputil /restart-device "ACPI\GXFP5130\1"`; with the
  shared key it is no longer needed: checked on 21 Dec 2026, the finger works on both systems. Turn off Windows Fast Startup so macOS sees the NTFS partition up to date.
- Sleep/wake is fine: the kext refuses access while asleep and the daemon reopens the sensor on wake.

## Results on this laptop

Same finger: 16/20 at a single press after a 30-press guided enrollment (it improves as views are learnt); another
finger: 0/10 accepted (best impostor score 5, threshold 7).

## Credits and licences

| Project | Author | Licence | Used for |
|---|---|---|---|
| [gxfpmoc](https://github.com/Void755/gxfpmoc) | Void755 | MIT (`gxfpmoc/LICENSE`) | Whole userspace protocol stack, PSK provisioning, recovery |
| [MateBookFP](https://github.com/OctoDevStudios/MateBookFP) | OctoDevStudios | MIT (`LICENSE-MateBookFP`) | Architecture (daemon + PAM + agent), `pam_gxfp.c`, `gxfp-agent.c` and `unlock_d.c` are based on theirs |
| SIGFM / goodix_sift (via MateBookFP, from libfprint) | M. Charette, N. England-Elbro, T. Mangliev, libfprint contributors | LGPL-2.1-or-later (`match/COPYING.LGPL-2.1`) | Matcher (`match/sigfm.c`, `goodix_sift.c`; `sigfm.orig.c` is the unmodified original) |
| [gxfp5130-linux](https://github.com/Metrohan/gxfp5130-linux) | Metrohan | GPL-2.0 | Reference only (enroll settings, recovery after errors); no code copied |
| [mbedTLS](https://github.com/Mbed-TLS/mbedtls) | Arm / Trusted Firmware | Apache-2.0 | TLS-PSK, downloaded by `scarica-dipendenze.sh` |
| [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK) | Acidanthera | BSD-3-Clause | Building the kext |

The kext, the SSDT, the IOKit transport, `gxfp_fp`, the scripts and the app were written for this laptop with the help
of Claude (Anthropic).

**Licence:** the code written for this project is MIT ([LICENSE](LICENSE)): use it as a base for other laptops with
Goodix sensors behind an EC mailbox. The third-party parts above keep their own licences (LGPL for the matcher).
