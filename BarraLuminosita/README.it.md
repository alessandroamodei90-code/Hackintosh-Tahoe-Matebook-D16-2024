# BarraLuminosita

🇬🇧 [English](README.md) · 🇮🇹 **Italiano**

Un piccolo plugin per [Lilu](https://github.com/acidanthera/Lilu), per macOS 26 Tahoe, che impedisce alla barra della luminosità di
rimbalzare dopo la pressione di un tasto.

## Il difetto

Se il pannello non dichiara la gradualità hardware, CoreBrightness divide ogni pressione in 10 piccoli cambi e manda un avviso per
ciascuno. Su questo portatile arrivavano fuori ordine e la barra teneva l'ultimo ricevuto. La luce invece finiva al livello
giusto, e per questo il difetto era difficile da vedere.

| | Senza il kext | Con il kext |
|---|---|---|
| Avvisi per pressione | 10, mescolati | 1 |
| Ultimo avviso = livello finale | sbagliato in 142 pressioni registrate su 149 | giusto in 4 passi simulati su 4 |

## La correzione

Causa e correzione sono state trovate da **[hatsn71](https://github.com/hatsn71/hackintosh-radeon-610m)** (patch 0073, GPL-2.0). In
`DSDeviceNew`, `movb $1,0x2d(%rbx)` diventa `movb $0,0x2d(%rbx)`. Questo kext applica quel byte in memoria, quando macOS carica la
pagina. Nessun file viene modificato. Controlla 15 byte in un punto fisso della pagina; se Apple cambia quel codice, il kext non fa nulla.

- Provato solo su macOS 26.7.5 (25G450), Huawei MateBook D16 2024. Si carica solo su Tahoe.
- Senza sfumatura la luce cambia di colpo a ogni pressione:
  [SmoothBacklight](https://github.com/alessandroamodei90-code/SmoothBacklight) riporta il passaggio graduale.
- Non corregge una barra che rimbalza **trascinando**. Qui è bastato togliere BrightnessKeys.kext e SSDT-BRT-DOS.
- Si aggancia a `_cs_validate_page` e `_cs_validate_range`, come fanno altri plugin Lilu.

## Installazione

Prendi `BarraLuminosita.kext` da `EFI/OC/Kexts` o compilalo, e aggiungilo al `config.plist` dopo Lilu. Si disattiva con il
boot-arg `-barraoff`. Controllo: `ioreg -l -d1 | grep BarraLuminosita` mostra `BarraLuminositaPronta = Yes` (aggancio riuscito) e
`BarraLuminositaPagine = 1` (pagine cambiate).

## Compilare

```bash
./fetch-deps.sh     # Lilu 1.7.2 e MacKernelSDK (commit 05094e5)
./build.sh          # -> build/BarraLuminosita.kext
```

`test/test.cpp` prova il riconoscimento sulla vera pagina di CoreBrightness e su tutta la libreria condivisa. Va lanciato senza il kext attivo.

## Licenza

GPL-2.0-only, vedi [LICENSE](LICENSE). `plugin_start.cpp` di Lilu, compilato dentro, è BSD-3-Clause. Scritto con l'aiuto di Claude (Anthropic).
