# WhateverXe for the MateBook D16 2024 (experimental)

*Italiano: [più in basso](#italiano).*

A personal build of [WhateverXe](https://github.com/b00t0x/WhateverXe) 0.8.7 for this laptop only (i5-12450H, iGPU `8086:46A3`,
macOS 26.7.5). It is **not** the kext used by `EFI/` in this repository, which stays on 0.8.6, and it is not an official release:
do not report its problems to the WhateverXe project.

## What it adds to 0.8.7

| Change | Boot arg | Origin |
|---|---|---|
| S0ix sleep and wake fixes | `-wex-s0-csb-resync -wex-d13-dc9-pwroff` | brandonedley |
| HDMI picture on a 4K TV | always on | mou7s and Mr.Runner (upstream #297), plus one fix of ours to the wait time |
| WebGL 2 in the WebKit GPU process | always on | upstream #276 |
| Wrong colours on some video surfaces | `-wex-plane-pitch` | ours |
| Compute work sent to the render engine only | `-wex-noccs` | upstream #163 |
| HDMI sound | `-wex-hdmi-audio` | based on work by jkbuha, adapted here |

The patch also contains an optional GPU preemption change (upstream #239) that is off and has never been tried here.

## Tested on 28 December 2026

- Boots from the internal disk; Metal works, no GPU restart in the log after that boot.
- HDMI: 4K TV in mirroring, picture and sound. 4K stops at 30 Hz, the limit of this port.
- HDMI sound came back after one 87-second sleep with the TV connected; the internal speakers also worked.
- With `-wex-noccs`, text recognition on a 40-page PDF in Preview finished without errors. Without it, the same test froze the
  screen and restarted the GPU.

## Known limits

- **AirPlay mirroring: the picture was frozen on one Samsung TV.** The Mac drew 60 frames per second but only 8-10 new ones reached
  AirPlay. The cause is not known, and it is not known whether this build is involved.
- One day of use. Not tested yet: a whole night on battery, USB-C video.
- After sleep, a few HDMI audio reads fail before it recovers.

## Trying it

Test from a USB stick first, and keep a stick with the 0.8.6 EFI. Replace `EFI/OC/Kexts/WhateverXe.kext` with this one and add
`-wex-plane-pitch -wex-noccs -wex-hdmi-audio` to the boot args. To go back, restore the old kext and remove the three boot args.

## Source

`whateverxe-d16.patch` is the full difference from the official 0.8.7, commit `9092eb4`:

```
git clone https://github.com/b00t0x/WhateverXe && cd WhateverXe
git checkout 9092eb4
git apply --index ../whateverxe-d16.patch
```

Then build it as described in the WhateverXe documentation. License: BSD-3-Clause, see `LICENSE.txt`.

---

## Italiano

Versione personale di [WhateverXe](https://github.com/b00t0x/WhateverXe) 0.8.7, solo per questo portatile (i5-12450H, iGPU
`8086:46A3`, macOS 26.7.5). **Non** è il kext usato dalla cartella `EFI/`, che resta alla 0.8.6, e non è una versione ufficiale:
non segnalare i suoi problemi al progetto WhateverXe.

**Cosa aggiunge** (origini e boot-arg nella tabella sopra): correzioni di sospensione e risveglio, immagine HDMI su TV 4K, WebGL 2,
colori sbagliati in alcuni video, calcolo solo sul motore grafico principale, audio HDMI. La patch contiene anche una modifica
facoltativa (#239), spenta e mai provata qui.

**Provato il 28 dicembre 2026**
- Avvio dal disco interno, Metal attivo, nessun riavvio della GPU nel registro dopo quell'avvio.
- TV 4K via HDMI in duplicazione, immagine e audio. In 4K si ferma a 30 Hz, limite di questa porta.
- Audio HDMI tornato dopo una sospensione di 87 secondi con la TV collegata; funzionano anche le casse interne.
- Con `-wex-noccs` il riconoscimento del testo su un PDF di 40 pagine in Anteprima finisce senza errori. Senza, la stessa prova ha
  bloccato lo schermo e riavviato la GPU.

**Limiti noti**
- **AirPlay: immagine ferma su una TV Samsung.** Il Mac disegna 60 immagini al secondo, ma ad AirPlay ne arrivano solo 8-10 nuove.
  La causa non è nota, e non si sa se c'entri questa versione.
- Un solo giorno d'uso. Ancora da provare: una notte intera a batteria, video via USB-C.
- Dopo la sospensione alcune letture dell'audio HDMI falliscono prima che si riprenda.

**Per provarla**: prima da chiavetta, tenendone una con la EFI 0.8.6. Sostituisci `EFI/OC/Kexts/WhateverXe.kext` e aggiungi
`-wex-plane-pitch -wex-noccs -wex-hdmi-audio` ai boot-arg. Per tornare indietro rimetti il kext di prima e togli i tre boot-arg.
