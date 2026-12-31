# TurboHWP

🇬🇧 [English](README.md) · 🇮🇹 **Italiano**

Plugin di Lilu che fa raggiungere il turbo pieno ai core veloci di un processore Alder Lake per portatili (CPUID `0x9A`, modelli da
4,4 GHz), con l'alimentatore collegato. Provato solo sull'i5-12450H del MateBook D16 2024 con macOS 26 (Darwin 25.6.0). Confronta il
codice del kernel byte per byte e non fa nulla se è diverso: **un aggiornamento di macOS può disattivarlo finché non viene adattato**.

**Perché.** macOS conta il livello della CPU a passi di 100 MHz. Su questi core veloci un passo vale circa 79 MHz, quindi chiedere 44
dà 3,4 GHz invece di 4,4. TurboHWP cambia quella richiesta, e solo quella, nel livello massimo dichiarato dal core (56). Core
efficienti e limiti di potenza e temperatura non vengono toccati.

**Versioni.**

| Versione | |
|---|---|
| 0.1.1 | Turbo sempre acceso con l'alimentatore. È la copia compilata in questo repository |
| 0.1.2 | Qualsiasi utente può comandarlo (`debug.turbohwp_on`), quindi un'app può farlo senza password |
| 0.1.3 | Mantiene la preferenza energetica (EPP) chiesta da macOS. Le versioni precedenti la mettevano a 0: con tutti i core al lavoro al limite di 35 W, quelli efficienti scendevano a 1,2 GHz e la CPU faceva circa il 13% di lavoro in meno che senza turbo |

Nessun valore fisso è il migliore in entrambi i casi: 0 dà 4,39 GHz su un core, quello di macOS (128) dà 3,79 GHz ma nessuna perdita
con tutti i core al lavoro. [Soglia Batteria](https://github.com/alessandroamodei90-code/SogliaBatteria/blob/main/README.it.md) 1.9 lo cambia
in base al carico. Misure: [`test/misure-20261231.txt`](test/misure-20261231.txt).

| sysctl | Significato |
|---|---|
| `debug.turbohwp` | stato, sola lettura |
| `debug.turbohwp_on` | 1 = acceso (all'avvio), 0 = spento. A batteria è sempre inattivo |
| `debug.turbohwp_epp` | -1 = preferenza di macOS (all'avvio), oppure 0–255: 0 velocità, 255 risparmio |
| `debug.turbohwp_desired` | 1 = chiede il livello 56 (all'avvio), 0 = decide la CPU. Per le prove |

Non serve la password: qualsiasi programma sul Mac può cambiarli. Argomento di avvio `-turbooff`: il kext non installa nulla.

**Compilazione:** `SDK=/percorso/MacKernelSDK LILU=/percorso/Lilu.kext ./build.sh`, con la versione DEBUG di Lilu. Poi sostituisci il kext
in `EFI/OC/Kexts`, prima da una chiavetta.

Derivato dalla parte HWP di [IntelHybridCores](https://github.com/rodgod-rr/IntelHybridCores). MIT, vedi [LICENSE](LICENSE).
