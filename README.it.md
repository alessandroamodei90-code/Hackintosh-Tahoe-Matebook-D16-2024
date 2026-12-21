# Huawei MateBook D16 (2024) – Hackintosh macOS Tahoe

🇬🇧 [English](README.md) · 🇮🇹 **Italiano**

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
| `plugin-SmoothBacklight/` | Sorgenti del plugin Lilu per la luminosità graduale, con test (`build.sh`, serve Lilu SDK), e `leggi-sensore.c` per leggere il sensore di luce |
| `SSDT-sorgenti/` | Sorgenti `.dsl` di tutti gli SSDT in uso, da aprire con MaciASL |
| `Note/` | Richiesta preparata per WhateverXe (transizioni luminosità). Superata dal plugin SmoothBacklight, la tengo come riferimento |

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
- Kext di supporto: `DeepIdleInputWake.kext` + SSDT-DEEPIDLE, SSDT-LIDWAKE.
  SSDT-PEPFWD è stato tolto: S0ixStandby usa già direttamente il dispositivo originale `PEPD`.
- Prova di una notte a batteria (8 h 17 min, coperchio chiuso): **da 78% a 75%**, circa 0,4%/h, con 11 brevi risvegli di manutenzione di macOS. Risveglio in 2,3 s aprendo il coperchio.

**Audio** – Funziona con `alcid=170` (prima tramite HDAUniversal in /Library/Extensions).

**Microfono interno** – È un DMIC collegato al DSP Intel SST, non al codec: serve TGLDmic (vedi `MicrofonoDMIC/`) con boot-arg `-tgldmicadlsvc`.

**USB** – Mappa fatta con USBToolBox, ora `USBMap.kext` + `XHCI-unsupported.kext`. UTBDefault non serve più.

**Luminosità** – SSDT-PNLF (`_UID 19`), SSDT-BRT-DOS, BrightnessKeys.kext e il plugin **SmoothBacklight.kext**.
- *Tasti (SSDT-BRT-DOS).* Il BIOS invia Fn+F1/F2 alla scheda grafica (`Notify(DD1F)`) solo se il bit 2 di `DSEN` è attivo
  e se `DIDX` vale `0x0400`. In Windows li impostano `GFX0._DOS` e il driver grafico, in macOS restano a zero.
  SSDT-BRT-DOS li imposta all'avvio, solo su macOS, così BrightnessKeys riceve i tasti dalla strada originale del BIOS.
  Ha sostituito SSDT-BRT-EC e i rename `_Q0A/_Q0B → XQ0A/XQ0B`.
- *Passaggi graduali (SmoothBacklight 1.4.0).* È un plugin Lilu fatto per questo portatile: rende graduali i cambi di
  luminosità decisi da macOS, che altrimenti avvengono a scatti. Modifica solo la chiamata `bklt` del framebuffer TGL,
  dopo aver controllato che i byte siano quelli attesi. Il minimo corrisponde a circa l'1% di luce, quindi lo schermo non si spegne mai del tutto.
  Si disattiva con il boot-arg `-smbloff`. È sperimentale: provato solo con la WhateverXe 0.8.6 di questo repo.
- La barra della luminosità di macOS rimbalza un po' al minimo e al massimo: la disegna macOS e la causa non è nota.

**ACPI: confronto con il BIOS originale** – Ogni SSDT e ogni patch sono stati confrontati con le tabelle originali del BIOS
(DSDT e SSDT 1–18), per tenere solo quello che serve davvero. Si è passati da 6 patch ACPI a **una sola** (`_OSI → XOSI`).

| Tolto | Perché |
|---|---|
| SSDT-GPI0 + rename `_STA` | Il BIOS accende già il GPIO (`GPHD = 0`, nome `INTC1055`); VoodooGPIO funziona senza |
| Rename `PNLF → XNLF` | Nel DSDT `PNLF` è una variabile di un'altra parte, non lo schermo |
| SSDT-BRT-EC + rename `_Q0A/_Q0B` | Sostituiti da SSDT-BRT-DOS |
| SSDT-PEPFWD | Inutile: `PEPD` è già visibile a macOS |
| SSDT-ALSD + rename `_STA` | Il sensore di luce restituisce sempre 60138 lux (valore di riempimento del BIOS): la luminosità automatica non può funzionare |
| SSDT-TPXX-I2C0 | Vecchia variante del trackpad, era già spenta |

Rimasti di proposito: **XOSI**, perché il BIOS imposta `OSYS` in `PC00._INI` e la usa subito dopo per preparare il trackpad
(`TPD0._INI`), quindi impostarla più tardi non servirebbe; **SSDT-TPXX-I2C0-GPIO**, perché il trackpad del BIOS (`TPD0`, `BLTP7840`)
sta sotto `PC00` e non sotto `I2C0`, dove lo cerca VoodooI2C.

**EC / tastiera** – Patch del kernel `AppleACPIEC: skip IBF SCI wait after first timeout` (specifica per 26.7.4 / 25G429: va ricontrollata dopo ogni aggiornamento di macOS).

**CPU** – CpuTopologyRebuild (`ctrsmt=full`), patch "force HT enabled", `lilucpu=16`, TurboHWP.kext.

## Stato attuale

- Boot di macOS: circa **30 secondi** (prima circa 2 minuti).
- Dual boot: **Windows compare nel menu di OpenCore** e si avvia normalmente.
- Sleep: S0i3.0 profondo, consumo circa 0,4%/h, provato per una notte intera a batteria (dettagli sopra).
- Luminosità: tasti e cursore con passaggi graduali (SmoothBacklight). ACPI semplificata: 13 SSDT e una sola patch.
- Configurazione aggiornata il 21 dicembre 2026.

## Problemi aperti

- Lettore di impronte: non funziona (normale su Hackintosh).
- Sensore di luce: assente nei fatti (vedi sezione ACPI), niente luminosità automatica.
- Il trackpad non risveglia dallo sleep profondo: usa la barra spaziatrice o apri il coperchio.
- WhateverXe: stabile solo la **0.8.6**. La 0.8.7 lascia lo schermo nero dopo lo spegnimento del display, la 0.9.0 si blocca.

## Installare da zero

1. BIOS: disattiva Secure Boot.
2. Copia `EFI/` nella partizione EFI (chiavetta per provare, poi disco interno).
3. Rimetti i tuoi dati SMBIOS nel `config.plist` (GenSMBIOS, MacBookPro16,2).
4. Dopo l'installazione: esegui `MicrofonoDMIC/installa.sh` per il microfono.
5. Per Windows: vedi `DriverWindows/LEGGIMI.txt`.
