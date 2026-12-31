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
| Impronte | Goodix GXFP5130 nel tasto di accensione, dietro la casella eSPI dell'EC (non USB) – kext nostro, vedi [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS) |
| SMBIOS | MacBookPro16,2 |
| BIOS | 1.13 – disattivare solo Secure Boot |
| macOS | Tahoe 26.7.5 (25G450) |

## Cosa c'è nel repo

| Cartella | Cosa contiene |
|---|---|
| `EFI/` | EFI completa e stabile (OpenCore, kext, SSDT, driver, temi). `apfs_aligned.efi` e `HfsPlus.efi` di Apple non sono inclusi: leggi "Installare da zero" prima di copiarla nella partizione EFI |
| `LICENSES/` | Testi delle licenze e link ai sorgenti di tutto ciò che è in `EFI/` ([tabella](LICENSES/README.md), in inglese) |
| `TurboHWP/` | Sorgenti del kext che fa arrivare i core veloci a 4,4 GHz con l'alimentatore ([README](TurboHWP/README.it.md)). I sorgenti sono della 0.1.3; le copie compilate qui (`EFI` e `TurboHWP/build`) sono ancora la 0.1.1, con il turbo sempre acceso quando l'alimentatore è collegato. Si compila con `build.sh`, serve [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK), non incluso |
| `MicrofonoDMIC/` | Microfono interno: kext + plug-in audio TGLDmic adattati al MateBook (`modifiche_matebook.diff`), script `installa.sh` / `rimuovi.sh`, sorgenti originali in `src/` |
| `Impronta/` | Spostato in un repository suo. Lettore d'impronte nel tasto di accensione (Goodix GXFP5130) per `sudo` e la schermata di blocco: kext, SSDT, servizio, modulo PAM, agente di sblocco e app Impronta. Vedi [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS) |
| `Sensori/` | App nella barra dei menu che mostra CPU, GPU, temperature, consumi (watt) e batteria. Un riquadro facoltativo sulla scrivania (spento di base, si attiva dalle impostazioni) mostra in tempo reale le temperature di CPU e SSD, con un grafico di 10 minuti; lo disegna l'app, non è un widget di macOS. L'elenco dei programmi più attivi viene letto solo mentre il pannello della barra dei menu è aperto; lo stesso vale per la velocità delle due ventole e per sei temperature interne, che richiedono SogliaBatteria.kext 1.1. La versione 1.8 mostra anche la frequenza reale della GPU, se WhateverXe la comunica: sempre con la patch facoltativa in `WhateverXe-D16/`, altrimenti solo a pannello aperto e per un numero limitato di letture per avvio. Dopo un blocco della grafica mostra un avviso nella barra dei menu fino al riavvio, perché la GPU può restare lenta. `build.sh` la compila e la installa in Applicazioni. Azioni per Comandi Rapidi: leggi un sensore, riepilogo, mostra la finestra (vedi sotto) |
| `Trasferimento-file-Android/` | App "Trasferimento file Android" (MTP via USB). `build.sh` la compila e la installa in Applicazioni. Azioni per Comandi Rapidi: stato del telefono, copia file sul telefono, copia le foto recenti sul Mac (vedi sotto) |
| `DriverWindows/` | Come procurarsi i driver Wi-Fi e trackpad per installare Windows 11 (`LEGGIMI.txt`, in italiano e inglese). I file dei driver non sono inclusi |
| `BarraLuminosita/` | Plugin Lilu che impedisce alla barra della luminosità di macOS di rimbalzare dopo un tasto (sorgenti, prova, licenza). Il kext compilato è in `EFI/` |
| `plugin-SmoothBacklight/` | Spostato in un repository suo: [SmoothBacklight](https://github.com/alessandroamodei90-code/SmoothBacklight) (plugin Lilu per la luminosità graduale, con test e lettore del sensore di luce) |
| Limite di ricarica | Progetto separato: [SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria) (kext e app nella barra dei menu per impostare il limite di ricarica da macOS). La EFI qui contiene il kext 1.0.0, che imposta solo il limite; ventole, temperature, modalità prestazioni e blocco Fn richiedono la 1.1, da compilare dai sorgenti. L'app si compila da quel repository |
| Percentuale reale | Progetto separato: [PercentualeReale](https://github.com/alessandroamodei90-code/PercentualeReale) (kext che impedisce a macOS di "allungare" la percentuale della batteria). La EFI qui lo contiene |
| `SMCBatteryManager-fix/` | Perché macOS poteva mostrare la batteria all'1% per qualche secondo, e la modifica di un byte usata nella EFI qui (in inglese) |
| `SSDT-sorgenti/` | Sorgenti `.dsl` di tutti gli SSDT in uso, da aprire con MaciASL |
| `WhateverXe-D16/` | **Sperimentale.** Versione propria di WhateverXe 0.8.7 con immagine e audio HDMI: kext, patch, prove fatte e limiti noti. Non è usata da `EFI/` |
| `Note/` | Richiesta preparata per WhateverXe (transizioni luminosità). Superata dal plugin SmoothBacklight, la tengo come riferimento |

**Sensori e Trasferimento file Android** si compilano con i soli Xcode Command Line Tools. Con Xcode completo hanno anche
l'icona a livelli di macOS 26 e le azioni per Comandi Rapidi, che macOS esegue solo se l'app è firmata con un certificato
"Apple Development" (basta un Apple ID gratuito). I passaggi sono nel [README di SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria/blob/main/README.it.md#comandi-rapidi-siri-e-spotlight);
gli script trovano il certificato da soli. Un'app firmata contiene il nome del certificato: per condividerne una copia,
compilala con `SIGN_IDENTITY=-`. Le azioni di copia sono state provate solo con un telefono simulato.

I `config_*_prima_del_*.plist` nelle cartelle TurboHWP e MicrofonoDMIC sono i config salvati prima di ogni modifica (anche quelli senza seriali).

## Boot-arg in uso

```
keepsyms=1 -allow3d -igfxdvmt -disablegfxfirmware -btleadv ctrsmt=full
-wex-s0-csb-resync -wex-d13-dc9-pwroff
-s0ixgpureset -s0ixpwrbtnwake -s0ixwifipm -s0ixlpssd3 -s0ixacnortc -s0ixecwake -s0ixclkpm -s0ixhdapm -s0ixtpmidle
alcid=170 lilucpu=16 -tgldmicadlsvc -gxfpwrite
```

`-gxfpwrite` permette a GXFP5130.kext di scrivere nel sensore (serve al servizio delle impronte); senza, il kext legge soltanto.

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

**Audio** – Funziona con **HDAUniversal** (Olarila) installato in `/Library/Extensions`. In questa EFI non c'è AppleALC, quindi il
boot-arg `alcid=170` rimasto nella configurazione non ha effetto.

**Microfono interno** – È un DMIC collegato al DSP Intel SST, non al codec: serve TGLDmic (vedi `MicrofonoDMIC/`) con boot-arg `-tgldmicadlsvc`.

**USB** – Mappa fatta con USBToolBox, ora `USBMap.kext` + `XHCI-unsupported.kext`. UTBDefault non serve più.

**Luminosità** – SSDT-PNLF (`_UID 19`), SSDT-BRT-EC, **BarraLuminosita.kext** e **SmoothBacklight.kext**. Cambiata il 28 dicembre.
- *Tasti (SSDT-BRT-EC).* Le richieste EC di Fn+F1/F2 (`_Q0A/_Q0B`) vanno direttamente a VoodooPS2 come pressioni di tasti, solo su macOS.
  Servono i rename `_Q0A/_Q0B → XQ0A/XQ0B`. Sostituisce SSDT-BRT-DOS e BrightnessKeys.kext: con quei due la barra della luminosità
  rimbalzava anche trascinando il cursore. Sono stati tolti insieme, quindi non si sa quale dei due fosse, né come.
- *Barra che rimbalza dopo un tasto (BarraLuminosita 1.0.0).* È macOS a dividere ogni pressione in 10 passetti e a mandare 10
  avvisi; qui arrivavano mescolati e la barra si fermava sull'ultimo ricevuto (sbagliato in 142 pressioni registrate su 149).
  Il kext cambia un byte di CoreBrightness in memoria, così l'avviso è uno solo per pressione. Causa e correzione sono state trovate da
  [hatsn71](https://github.com/hatsn71/hackintosh-radeon-610m). Sorgenti e dettagli: [`BarraLuminosita/`](BarraLuminosita/README.it.md).
  Si disattiva con `-barraoff`.
- *Passaggi graduali (SmoothBacklight 1.6.0).* Con un solo avviso per pressione la luce cambierebbe di colpo; questo plugin Lilu la fa scorrere.
  Modifica solo la chiamata `bklt` del framebuffer TGL, dopo aver controllato che i byte siano quelli attesi. Dalla 1.6.0 i livelli sono
  esattamente quelli di macOS, quindi **con la barra a zero lo schermo è nero**: per riaccenderlo premi il tasto che alza la luminosità.
  Sorgenti e test: [SmoothBacklight](https://github.com/alessandroamodei90-code/SmoothBacklight). Si disattiva con `-smbloff`.
- In uso sul portatile dell'autore con la WhateverXe 0.8.7 sperimentale di `WhateverXe-D16/`. La combinazione esatta in `EFI/`
  (questi file con WhateverXe 0.8.6) non è stata avviata. Stop e risveglio con le versioni finali sono ancora da controllare.

**ACPI: confronto con il BIOS originale** – Ogni SSDT e ogni patch sono stati confrontati con le tabelle originali del BIOS
(DSDT e SSDT 1–18), per tenere solo quello che serve davvero. Si è passati da 6 patch ACPI a **una sola** (`_OSI → XOSI`); i tre rename della batteria per SSDT-BATT e i due dei tasti luminosità sono stati aggiunti dopo.

| Tolto | Perché |
|---|---|
| SSDT-GPI0 + rename `_STA` | Il BIOS accende già il GPIO (`GPHD = 0`, nome `INTC1055`); VoodooGPIO funziona senza |
| Rename `PNLF → XNLF` | Nel DSDT `PNLF` è una variabile di un'altra parte, non lo schermo |
| SSDT-BRT-DOS + BrightnessKeys.kext | Sostituiti da SSDT-BRT-EC e dai suoi due rename: la barra della luminosità rimbalzava trascinando |
| SSDT-PEPFWD | Inutile: `PEPD` è già visibile a macOS |
| SSDT-ALSD + rename `_STA` | Il sensore di luce restituisce sempre 60138 lux (valore di riempimento del BIOS): la luminosità automatica non può funzionare |
| SSDT-TPXX-I2C0 | Vecchia variante del trackpad, era già spenta |

Rimasti di proposito: **XOSI**, perché il BIOS imposta `OSYS` in `PC00._INI` e la usa subito dopo per preparare il trackpad
(`TPD0._INI`), quindi impostarla più tardi non servirebbe; **SSDT-TPXX-I2C0-GPIO**, perché il trackpad del BIOS (`TPD0`, `BLTP7840`)
sta sotto `PC00` e non sotto `I2C0`, dove lo cerca VoodooI2C.

**Lettura della batteria (SSDT-BATT)** – A volte la batteria spariva all'avvio e il portatile risultava attaccato alla corrente.
`AppleACPIEC` di Apple rifiuta le letture EC più larghe di 8 bit; ECEnabler lo corregge con un aggancio, che però su questo
portatile a volte mancava pur con il kext caricato (il perché esatto non è noto). **SSDT-BATT** lo sostituisce: riscrive i tre
metodi batteria del BIOS (`_BIX`, `_BST`, `ECBM`) in modo che ogni valore sia letto un byte alla volta, con tre rename ACPI, e
solo su macOS. Non dipende dalla versione di macOS. È scritto per il **BIOS 1.13**: dopo un aggiornamento del BIOS va riacceso
ECEnabler e vanno ricontrollate le tabelle. ECEnabler.kext è ancora nella EFI, disattivato.

**Attesa EC all'avvio** – Patch del kernel `AppleACPIEC: no SCI wait for IBF`: un interrupt che su questo EC non arriva mai
costava un secondo (attesa massima da 1001 ms a 2 ms). È specifica per 26.7.5 / 25G450; su un'altra versione semplicemente
non si applica. La vecchia patch `skip IBF SCI wait after first timeout` resta, disattivata.

**CPU** – CpuTopologyRebuild (`ctrsmt=full`), patch "force HT enabled", `lilucpu=16`, TurboHWP.kext (con la 0.1.3, da compilare dai sorgenti, il turbo segue l'interruttore della modalità prestazioni dell'app Soglia Batteria).

**Limite di ricarica** – SogliaBatteria.kext chiama il metodo del BIOS dietro l'interfaccia WMI di Huawei (`\_SB.WMI1`, `WMAA`) per
leggere e impostare le soglie di ricarica; un'app nella barra dei menu offre i preset. All'avvio legge soltanto. La versione 1.1 legge anche ventole e temperature e
gestisce modalità prestazioni e blocco Fn. Dettagli: [SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria).

**Batteria all'1% per un momento** – SMCBatteryManager 1.3.8 azzera i suoi valori per qualche millisecondo quando la batteria diventa piena o
comincia a scaricarsi; se macOS li legge proprio allora, mostra 1%. La EFI contiene la versione RELEASE ufficiale con un byte
cambiato. Dettagli ed effetto collaterale: [SMCBatteryManager-fix](SMCBatteryManager-fix/README.md).

**Lettore d'impronte** – Il Goodix GXFP5130 non è un dispositivo USB: comunica attraverso la casella eSPI dell'EC.
GXFP5130.kext gestisce quella casella e SSDT-GXFP espone i tre GPIO del sensore (interrupt, write-done, read-done); sopra gira
[gxfpmoc](https://github.com/Void755/gxfpmoc) di Void755, portato su macOS. Sblocca `sudo` (PAM) e la schermata di
blocco, e l'app Impronta aggiunge o toglie le dita. **macOS e Windows usano la stessa chiave del sensore**, così Windows
Hello continua a funzionare nel doppio avvio. Richieste di amministratore, schermata di accesso e risveglio col tocco sono aggiunte
facoltative; per il risveglio serve il kext 0.2.0, mentre la EFI qui ha ancora lo 0.1.1. Dettagli, script e crediti: [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS).

## Stato attuale

- Boot di macOS: circa **30 secondi** (prima circa 2 minuti).
- Dual boot: **Windows compare nel menu di OpenCore** e si avvia normalmente.
- Impronta: `sudo` e schermata di blocco con il dito su macOS, Windows Hello su Windows, stessa chiave del sensore.
- Sleep: S0i3.0 profondo, consumo circa 0,4%/h, provato per una notte intera a batteria (dettagli sopra).
- Luminosità: tasti e cursore con passaggi graduali, e la barra non rimbalza più. ACPI semplificata: 15 SSDT (13 + SSDT-GXFP per il lettore d'impronte + SSDT-BATT per la batteria) e sei patch ACPI (`_OSI → XOSI`, i tre rename della batteria e i due dei tasti luminosità).
- Limite di ricarica: si imposta da macOS (70%, 80%, 100% o personalizzato) e resta dopo un riavvio. Resta anche dopo lo stop col coperchio.
- Lilu, VirtualSMC, SMCProcessor e SMCBatteryManager ora sono versioni RELEASE (erano DEBUG), stesse versioni.
- Batteria: letta tramite SSDT-BATT con ECEnabler spento; controllata dopo l'avvio e dopo lo stop col coperchio con alimentatore staccato (un giorno di prove). Windows non controllato con questa modifica.
- Configurazione aggiornata il 28 dicembre 2026 (solo la luminosità; il resto è del 22 dicembre).

## Problemi aperti

- Sensore di luce: assente nei fatti (vedi sezione ACPI), niente luminosità automatica.
- Il trackpad non risveglia dallo sleep profondo: usa la barra spaziatrice o apri il coperchio.
- WhateverXe: tra le versioni ufficiali qui è stabile solo la **0.8.6**. La 0.8.7 lascia lo schermo nero dopo lo spegnimento del display, la 0.9.0 si blocca.
  Una 0.8.7 sperimentale fatta per questo portatile, con immagine e audio HDMI, è in [`WhateverXe-D16/`](WhateverXe-D16/README.md). È in uso dal 28 dicembre.
- AirPlay: con quella versione sperimentale l'immagine è rimasta ferma su una TV Samsung; causa non nota.
- AirDrop: spento con i kext di questa EFI, perché ForbiddenItlwm 0.7.0 non riconosce la 26.7.5. Con
  [ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm) 0.8.0-alpha.2 e BTLEAdvFixup 0.9.15 (non inclusi qui) funziona nei due sensi su
  questo portatile, in uso dal 25 dicembre. Il prezzo: il Wi-Fi risponde più lentamente (ping al router circa 16-19 ms, contro 9-12 ms con l'interfaccia di AirDrop spenta).
- Trackpad: di rado si blocca durante l'uso. Le correzioni sono state proposte a VoodooI2CHID (pull request
  [96](https://github.com/VoodooI2C/VoodooI2CHID/pull/96) e [97](https://github.com/VoodooI2C/VoodooI2CHID/pull/97), chiuse senza essere accettate); non sono in questa EFI.
- Mai caricare `IntelBTPatcher` insieme a `BTLEAdvFixup`: agganciano le stesse funzioni e Lilu va in panic all'avvio.
- Aggiornamenti di macOS: qui il pacchetto incrementale fallisce (`bluetoothd does not verify`); quello completo proposto dopo si installa.
- Schermata di accesso con lo sfondo di default: la finestra di accesso non poteva leggere `/var/db/Wallpapers`. Rimedio:
  `sudo chmod -R +a "_securityagent allow read,execute,readattr,readextattr,readsecurity,file_inherit,directory_inherit" /var/db/Wallpapers`
- Righe verdi sullo sfondo di default `DefaultAerial.heic`: difetto del driver grafico; usa un'altra immagine.
- Visto una volta su 26 avvii: trackpad non rilevato. È bastato riavviare.

### Messaggi che puoi ignorare

- `ISH not managed` nell'app di S0ixStandby: questo portatile non ha un hub dei sensori Intel da gestire.
- `IOVersatile failed to load` nel log del kernel: un driver per Apple Silicon che su Intel è un guscio vuoto; ci prova solo all'avvio.
- Rapporti `shutdownStall`: solo processi di sistema, lo spegnimento dura un paio di secondi in più.

## Installare da zero

1. BIOS: disattiva Secure Boot.
2. Copia `EFI/` nella partizione EFI (chiavetta per provare, poi disco interno). Mancano due driver di Apple, che non si possono
   ridistribuire. Ai dischi APFS pensa OpenCore da solo (`EnableJumpstart`, attivo in questo config). Per avviare un programma di
   installazione di macOS (HFS+) aggiungi `HfsPlus.efi` e attivalo: vedi [LICENSES](LICENSES/README.md#not-included-apples-file-system-drivers). Questa variante non è ancora stata provata sul portatile.
3. Rimetti i tuoi dati SMBIOS nel `config.plist` (GenSMBIOS, MacBookPro16,2).
4. Dopo l'installazione: il pacchetto [WhateverXe-Graphics](https://github.com/b00t0x/WhateverXe-Graphics) per la grafica, HDAUniversal.kext
   di Olarila in `/Library/Extensions` per l'audio e `MicrofonoDMIC/installa.sh` per il microfono.
5. Impronte: segui [GXFP5130-macOS](https://github.com/alessandroamodei90-code/GXFP5130-macOS) (compilazione, registrazione, `sudo`, schermata di blocco, chiave condivisa con Windows).
6. Limite di ricarica: compila l'app Soglia Batteria da [SogliaBatteria](https://github.com/alessandroamodei90-code/SogliaBatteria) (`./app/build.sh`).
7. Per Windows: vedi `DriverWindows/LEGGIMI.txt`.

## Crediti

Questo progetto si regge quasi tutto sul lavoro di altri. Grazie a ogni sviluppatore elencato qui.
Ogni software mantiene la propria licenza: testi e link ai sorgenti sono in [LICENSES](LICENSES/README.md).

### Bootloader e base

| Componente | Autore | A cosa serve |
|---|---|---|
| [OpenCore](https://github.com/acidanthera/OpenCorePkg) (OpenCore, OpenRuntime, OpenCanopy, ResetNvramEntry) | Acidanthera | Bootloader, menu di avvio |
| [OcBinaryData](https://github.com/acidanthera/OcBinaryData) (temi) | Acidanthera | Grafica del menu (il suo HfsPlus.efi non è incluso) |
| [Lilu](https://github.com/acidanthera/Lilu) | vit9696, Acidanthera | Base usata dalla maggior parte dei kext |
| [VirtualSMC](https://github.com/acidanthera/VirtualSMC) + SMCProcessor, SMCBatteryManager | vit9696, usrsse2, Acidanthera | Emulazione SMC, sensori CPU, batteria (SMCBatteryManager ha un byte modificato, vedi `SMCBatteryManager-fix/`) |
| [RestrictEvents](https://github.com/acidanthera/RestrictEvents) | vit9696, Acidanthera | Correzioni di sistema |
| [NVMeFix](https://github.com/acidanthera/NVMeFix) | Acidanthera | Risparmio energetico dell'SSD NVMe |
| AMFIPass, distribuito con [OpenCore Legacy Patcher](https://github.com/dortania/OpenCore-Legacy-Patcher) | Dhinak G | Compatibilità AMFI |

### Grafica e schermo

| Componente | Autore | A cosa serve |
|---|---|---|
| [WhateverXe](https://github.com/b00t0x/WhateverXe) 0.8.6 | b00t0x e collaboratori | Grafica Intel Xe / Alder Lake |
| [WhateverXe-Graphics](https://github.com/b00t0x/WhateverXe-Graphics) 0.4.6 | b00t0x | Pacchetto grafico di sistema |
| [WhateverGreen](https://github.com/acidanthera/WhateverGreen) | Acidanthera | Il suo backlight smoother ha ispirato SmoothBacklight |
| [hackintosh-radeon-610m](https://github.com/hatsn71/hackintosh-radeon-610m) (GPL-2.0) | hatsn71 | Causa e correzione di un byte della barra che rimbalza, usate in BarraLuminosita |
| [BrightnessKeys](https://github.com/acidanthera/BrightnessKeys) | Acidanthera | Tasti luminosità fino al 28 dicembre 2026, non più incluso |

### CPU e risparmio energetico

| Componente | Autore | A cosa serve |
|---|---|---|
| [CpuTopologyRebuild](https://github.com/b00t0x/CpuTopologyRebuild) | b00t0x | Topologia dei core ibridi P/E |
| [IntelHybridCores](https://github.com/rodgod-rr/IntelHybridCores) (MIT) | Rodrigo Lacerda Rangel Santos (rodgod-rr), fork di hchyhchyxh | Base del codice HWP di TurboHWP |
| [S0ixStandby](https://github.com/labrouss/S0ixStandby) (BSD-3-Clause) | labrouss | Sleep S0ix; da qui vengono SSDT-DEEPIDLE e SSDT-LIDWAKE |
| DeepIdleInputWake | [agostino64](https://github.com/agostino64), basato su `kern_g15_kbdwake.cpp` di rodgod-rr (WhateverXe #80) | Risveglio da tastiera dal Deep Idle |
| [ECEnabler](https://github.com/averycblack/ECEnabler) | 1Revenger1 (averycblack) | Accesso all'embedded controller (ora disattivato, sostituito da SSDT-BATT) |

### Input, USB, archiviazione

| Componente | Autore | A cosa serve |
|---|---|---|
| [VoodooI2C](https://github.com/VoodooI2C/VoodooI2C) + [VoodooI2CHID](https://github.com/VoodooI2C/VoodooI2CHID) | Alexandre Daoud e il team VoodooI2C | Trackpad I2C |
| [VoodooGPIO](https://github.com/VoodooI2C/VoodooGPIO) | CoolStar | Interrupt GPIO del trackpad |
| [VoodooPS2](https://github.com/acidanthera/VoodooPS2) + [VoodooInput](https://github.com/acidanthera/VoodooInput) | Acidanthera, Kishor Prins e collaboratori | Tastiera, gesti |
| [USBToolBox](https://github.com/USBToolBox/tool) | Dhinak G | Creazione di USBMap.kext |
| XHCI-unsupported ([OS-X-USB-Inject-All](https://github.com/RehabMan/OS-X-USB-Inject-All)) | RehabMan | Supporto del controller USB |

### Wi-Fi e Bluetooth

| Componente | Autore | A cosa serve |
|---|---|---|
| [itlwm](https://github.com/OpenIntelWireless/itlwm) | zxystd e OpenIntelWireless | Driver Wi-Fi Intel |
| [IntelBluetoothFirmware](https://github.com/OpenIntelWireless/IntelBluetoothFirmware) | zxystd e OpenIntelWireless | Bluetooth Intel |
| [ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm) (GPL-2.0) | retropineaple, basato su AirportItlwm per Tahoe di [laobamac](https://github.com/laobamac) e su itlwm | Wi-Fi con AirDrop (AWDL) |
| BTLEAdvFixup (GPL-3.0) | [retropineaple](https://github.com/retropineaple) | Advertising Bluetooth LE |
| BlueToolFixup ([BrcmPatchRAM](https://github.com/acidanthera/BrcmPatchRAM)) | Acidanthera | Correzioni dello stack Bluetooth |

### Audio e microfono

| Componente | Autore | A cosa serve |
|---|---|---|
| [TGLDmic](https://github.com/labrouss/TGLDmic) (BSD-3-Clause) | labrouss e collaboratori | Microfono DMIC interno |
| [TGLDmic-Enhanced](https://github.com/rodrigosalesf/TGLDmic-Enhanced) | rodrigosalesf | Versione adattata qui al MateBook (`MicrofonoDMIC/`) |
| [Sound Open Firmware](https://github.com/thesofproject/sof-bin), [LatSOFAudio](https://github.com/shubhambanekar/LatSOFAudio) | Progetto SOF e Intel; shubhambanekar | Firmware del DSP e ricerche su cui si basa TGLDmic |
| HDAUniversal | Olarila | Audio (in `/Library/Extensions`) |

### ACPI e strumenti

| Strumento | Autore | A cosa serve |
|---|---|---|
| [OpCore Simplify](https://github.com/lzhoang2801/OpCore-Simplify) | lzhoang2801 | Generazione degli SSDT di base (OEM ID `ZPSS`) |
| [SSDTTime](https://github.com/corpnewt/SSDTTime) | CorpNewt | SSDT-XOSI (OEM ID `CORP`) |
| [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS), [ProperTree](https://github.com/corpnewt/ProperTree) | CorpNewt | Dati SMBIOS, modifica di config.plist |
| [MaciASL](https://github.com/acidanthera/MaciASL), [ACPICA iasl](https://github.com/acpica/acpica) | Acidanthera; Intel e il progetto ACPICA | Lettura e compilazione delle tabelle ACPI |
| [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK) | Acidanthera | Compilazione di TurboHWP, SmoothBacklight e BarraLuminosita |
| [Ventoy](https://github.com/ventoy/Ventoy) | longpanda | Chiavetta per installare Windows |

### Fatto per questo progetto

SmoothBacklight, BarraLuminosita, SSDT-BRT-EC, SSDT-BATT, PercentualeReale, SSDT-TPXX-I2C0-GPIO, TurboHWP, SogliaBatteria, USBMap.kext, le app Sensori e Trasferimento file Android e il lettore d'impronte Impronta sono stati scritti
o adattati per questo portatile. Gran parte di quel codice, e il confronto degli SSDT con le tabelle originali del BIOS,
è stata fatta con l'aiuto di Claude (Anthropic).

Se un tuo lavoro è usato qui e manca o è citato in modo sbagliato, apri una issue e lo correggo.
