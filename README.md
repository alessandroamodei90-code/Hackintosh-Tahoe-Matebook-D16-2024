# Huawei MateBook D16 (2024) – Hackintosh macOS Tahoe

Archivio personale di tutto il lavoro fatto per far girare macOS Tahoe (OpenCore) sul MateBook D16 2024,
più i driver e gli strumenti usati per Windows 11 in dual boot.

> ⚠️ Nel `config.plist` di questo repo **numero di serie, MLB, SystemUUID e ROM sono stati sostituiti con segnaposto**.
> Prima di usarlo rigenera i tuoi valori con GenSMBIOS (modello `MacBookPro16,2`) oppure rimetti quelli che usi già,
> altrimenti iCloud/iMessage non funzionano.

## Hardware

| Componente | Dettaglio |
|---|---|
| Portatile | Huawei MateBook D16 2024 (PCI subsystem 19E5:3E73) |
| CPU | Intel Core i5-12450H (Alder Lake-H) |
| iGPU | Intel UHD 0x46A3 – gestita da **WhateverXe** |
| RAM | 16 GB |
| Display | 1920x1200 eDP, pannello CSOT MNG007QS1-2 (EDID 0x0E6F / 0x162D) |
| Audio | Conexant SN6140 (14F1:1F87) su HDA Intel 8086:51C8; microfoni digitali (DMIC) su Intel SST |
| Wi-Fi / BT | Intel (PCI 8086:51F0) – ForbiddenItlwm + IntelBluetoothFirmware |
| Trackpad | I2C (VoodooI2C + VoodooI2CHID, GPIO) |
| SMBIOS | MacBookPro16,2 |
| BIOS | 1.13 – disattivare solo Secure Boot |
| macOS | Tahoe 26.7.4 (25G429) |

## Cosa c'è nel repo

| Cartella | Cosa contiene |
|---|---|
| `EFI/` | EFI completa in uso (OpenCore, kext, SSDT, driver, temi). Va copiata così com'è nella partizione EFI |
| `TurboHWP/` | Sorgenti del kext fatto apposta per il turbo/HWP della CPU (compila con `build.sh`, serve [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK), non incluso) |
| `MicrofonoDMIC/` | Microfono interno: kext + plug-in audio TGLDmic adattati al MateBook (`modifiche_matebook.diff`), script `installa.sh` / `rimuovi.sh`, sorgenti originali in `src/` |
| `Sensori/` | App nella barra dei menu che mostra CPU, GPU, temperature, consumi (watt) e batteria (compila con `build.sh`) |
| `Ponte/` | App "Trasferimento file Android" (MTP via USB) |
| `DriverWindows/` | Driver Wi-Fi e trackpad per installare Windows 11 (istruzioni in `LEGGIMI.txt`) |
| `Note/` | Richiesta preparata per WhateverXe (transizioni luminosità) |

I `config_*_prima_del_*.plist` nelle cartelle TurboHWP e MicrofonoDMIC sono i config salvati prima di ogni modifica (anche quelli senza seriali).

## Boot-arg in uso

```
keepsyms=1 -allow3d -igfxdvmt -disablegfxfirmware -btleadv ctrsmt=full
-wex-s0-csb-resync -wex-d13-dc9-pwroff
-s0ixgpureset -s0ixpwrbtnwake -s0ixwifipm -s0ixlpssd3 -s0ixacnortc -s0ixecwake -s0ixclkpm -s0ixhdapm -s0ixtpmidle
alcid=170 lilucpu=16 -tgldmicadlsvc
```

SIP: `csr-active-config = 030A0000`. SecureBootModel: Disabled.

## Come è stato sistemato ogni problema

**Sleep / risveglio (S0ix)** – Il portatile non ha S3: si usa [S0ixStandby](https://github.com/labrouss/S0ixStandby) di labrouss.
- Indispensabile `-wex-s0-csb-resync` con WhateverXe, altrimenti lo schermo non torna.
- **Risultato attuale:** raggiunge S0i3.0 con **SLP_S0 al 99,9%**, **package PC10 al 99%**, **core CC7 al 99%**;
  consumo in sleep circa **0,48% di batteria all'ora**.
- Prima base stabile, ormai superata: `-s0ixwifipm -s0ixpwrbtnwake` (si fermava a PC8). Ora si usano tutti i boot-arg `-s0ix…` elencati sopra.
- ❌ **Non usare `-s0ixd3`**: al risveglio si blocca (prima il trackpad, poi tutto), soprattutto a batteria.
- `-s0ixpcidump` da solo è innocuo (solo diagnostica).
- Kext di supporto: `DeepIdleInputWake.kext` + SSDT-DEEPIDLE, SSDT-PEPFWD, SSDT-LIDWAKE.

**Audio** – Funziona con `alcid=170` (prima tramite HDAUniversal in /Library/Extensions).

**Microfono interno** – È un DMIC collegato al DSP Intel SST, non al codec: serve TGLDmic (vedi `MicrofonoDMIC/`) con boot-arg `-tgldmicadlsvc`.

**USB** – Mappa fatta con USBToolBox, ora `USBMap.kext` + `XHCI-unsupported.kext`. UTBDefault non serve più.

**Luminosità** – SSDT-PNLF (`_UID 19`), SSDT-BRT-EC con rename `_Q0A/_Q0B → XQ0A/XQ0B` e BrightnessKeys.kext.
Le transizioni con i tasti sono a scatti: richiesta di funzione per WhateverXe preparata in `Note/`.

**EC / tastiera** – Patch del kernel `AppleACPIEC: skip IBF SCI wait after first timeout` (specifica per 26.7.4 / 25G429: va ricontrollata dopo ogni aggiornamento di macOS).

**CPU** – CpuTopologyRebuild (`ctrsmt=full`), patch "force HT enabled", `lilucpu=16`, TurboHWP.kext.

## Stato attuale

- Boot di macOS: circa **30 secondi** (prima circa 2 minuti).
- Dual boot: **Windows compare nel menu di OpenCore** e si avvia normalmente.
- Sleep: S0i3.0 profondo, consumo circa 0,48%/h (dettagli sopra).

## Problemi aperti

- Lettore di impronte: non funziona (normale su Hackintosh).

## Installare da zero

1. BIOS: disattiva Secure Boot.
2. Copia `EFI/` nella partizione EFI (chiavetta per provare, poi disco interno).
3. Rimetti i tuoi dati SMBIOS nel `config.plist` (GenSMBIOS, MacBookPro16,2).
4. Dopo l'installazione: esegui `MicrofonoDMIC/installa.sh` per il microfono.
5. Per Windows: vedi `DriverWindows/LEGGIMI.txt`.
