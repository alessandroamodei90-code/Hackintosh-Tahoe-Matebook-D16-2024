<p align="center"><img src="app/Icona/icona-1024.png" width="160" alt="Icona di Impronta"></p>

# Impronta – lettore d'impronte su macOS (Goodix GXFP5130)

Il MateBook D16 2024 ha un sensore d'impronte Goodix **GXFP5130** nel tasto di accensione. Questa cartella lo fa
funzionare su macOS Tahoe per **`sudo`** e per **sbloccare la schermata di blocco**, con una piccola app per gestirlo.

**Non è Touch ID**: manca il Secure Enclave, quindi Apple Pay, le richieste Touch ID del portachiavi e il login dopo
un riavvio chiedono sempre la password. La password funziona sempre.

English version: [README.md](README.md).

## Come funziona

```
tasto di accensione ── casella eSPI dell'EC ── GXFP5130.kext ── servizio gxfp_fp (root) ──┬── pam_gxfp.so  (sudo)
                       (MMIO 0xFE800000)        + SSDT-GXFP     TLS-PSK, cattura,          ├── gxfp-agent   (schermata di blocco)
                                                (metodi GPIO)   confronto, impronte        └── Impronta.app (stato, dita)
```

| Pezzo | Cartella | Cosa fa |
|---|---|---|
| `GXFP5130.kext` | `kext/` | Ponte solo-root verso la casella dell'EC: legge la finestra, scrive un frame, impulsi read/write-done, attesa IRQ. Scrive solo con il boot-arg `-gxfpwrite`. Nessuna logica del sensore nel kernel |
| `SSDT-GXFP.aml` | `acpi/` | Aggiunge `GFIR/GFWD/GFRD/...` sotto `\_SB.SPBA`: macOS lascia a un kext solo i metodi del proprio dispositivo, quindi questi avvolgono `\_SB.GGIV/SGOV/GGOV` per i tre pin del sensore |
| gxfpmoc per macOS | `gxfpmoc/` | [Void755/gxfpmoc](https://github.com/Void755/gxfpmoc) (protocollo, TLS-PSK, decodifica immagini) con il trasporto Linux `/dev/gxfp` sostituito da `src/io/dev_iokit.c` |
| `gxfp_fp` | `match/` | Registrazione / verifica e **servizio** (`gxfp_fp daemon`, LaunchDaemon `local.gxfpd`). Confronto FAST/BRIEF/RANSAC "sigfm" di MateBookFP. Impara dalle pressioni riconosciute bene (fino a 24 viste in più per dito) |
| `pam_gxfp.so` | `pam/` | Modulo `auth sufficient` in `/etc/pam.d/sudo_local`: 3 pressioni o 10 secondi, poi la password. Saltato via SSH |
| `gxfp-agent` | `agent/` | LaunchAgent: sulla schermata di blocco, dopo il riconoscimento, scrive la password di login salvata nel **portachiavi di Sistema** (solo root). Serve il permesso Accessibilità |
| `Impronta.app` | `app/` | Stato di lettore/servizio/sudo/sblocco, aggiornamento della password salvata, aggiunta e rimozione dita (30 pressioni guidate) |
| `gxfpctl` | `tools/` | Diagnosi a basso livello (info del kext, lettura casella, IRQ, comando versione) |

## Installazione

```bash
./scarica-dipendenze.sh        # mbedTLS 3.6.8 (con controllo sha256) e MacKernelSDK in terzi/
./compila-tutto.sh             # tutto in build/ (per l'SSDT serve iasl di MaciASL)
```

1. **OpenCore**: aggiungi `build/GXFP5130.kext` (Kernel > Add, MinKernel 25.0.0), `build/SSDT-GXFP.aml` (ACPI > Add) e il
   boot-arg `-gxfpwrite`. `efi-interna.sh` lo fa sulla EFI interna con un backup (`--annulla` torna indietro);
   `prova-chiavetta.sh` fa lo stesso su una chiavetta per provare prima. Il sensore va attivato nel BIOS.
2. **Chiave del sensore**: quella di fabbrica è sigillata da Windows (DPAPI) e non si legge su macOS, quindi se ne
   scrive una nuova: `sudo ./nuova-chiave.sh` (salva prima i blocchi originali, non sovrascrive una chiave esistente),
   poi `sudo ./verifica-chiave.sh`.
3. **Registra** un dito: `sudo build/gxfp_fp enroll <utente>-indice 30` (le altre dita dall'app).
4. **sudo**: `sudo ./installa-sudo.sh` (servizio + PAM; `disinstalla` toglie tutto).
5. **Schermata di blocco**: `sudo ./sblocco.sh attiva`, poi consenti `/usr/local/bin/gxfp-agent` in
   Impostazioni di Sistema > Privacy e sicurezza > Accessibilità (`disattiva` lo toglie insieme alla password salvata).
6. **App**: `app/build.sh` compila `Impronta.app` e la sposta in Applicazioni.

Impronte registrate, immagini e chiave restano in `/var/db/gxfp` (root, 0700) e non entrano mai nel repo
(vedi `.gitignore`).

## Cose imparate per strada

- **Sensore bloccato in `locked`** dopo una connessione TLS fallita: risponde solo alla richiesta di stato. Si sblocca
  con lo stesso recupero che il driver Linux fa dopo ogni errore (avviso di alimentazione, sblocco TLS, riavvio del
  microcontrollore); il servizio lo fa da solo, `sblocca-sensore.sh` a mano.
- **Chiave persa dopo uno spegnimento** (successo una volta): il sensore è ripartito con una chiave sigillata da Windows
  e la connessione falliva con `INVALID_MAC`. Il servizio riscrive la stessa chiave una volta per accensione
  (`riscrivi-chiave.sh` a mano). La seconda volta, scritta subito dopo il riavvio del microcontrollore, è sopravvissuta.
- **Doppio avvio con Windows**: il sensore tiene una sola chiave. Se il driver Goodix di Windows la riscrive, macOS
  rimette la sua al primo uso e poi Windows potrebbe dover registrare di nuovo il dito. Farli convivere è ancora da fare.
- Stop e riattivazione vanno bene: il kext rifiuta l'accesso durante lo stop e il servizio riapre il sensore al risveglio.

## Risultati su questo portatile

Stesso dito: 16 su 20 alla singola pressione dopo una registrazione guidata da 30 pressioni (migliora con le viste
imparate); altro dito: 0 su 10 accettati (punteggio massimo 5, soglia 7).

## Crediti e licenze

Vedi la tabella nel [README in inglese](README.md#credits-and-licences): gxfpmoc (Void755, MIT), MateBookFP
(OctoDevStudios, MIT, `LICENSE-MateBookFP`), SIGFM / goodix_sift (LGPL-2.1 o successiva, `match/COPYING.LGPL-2.1`),
gxfp5130-linux di Metrohan (solo come riferimento), mbedTLS (Apache-2.0, scaricato a parte), MacKernelSDK (Acidanthera).
Kext, SSDT, trasporto IOKit, `gxfp_fp`, script e app sono stati scritti per questo portatile con l'aiuto di Claude (Anthropic).

**Licenza:** il codice scritto per questo progetto è MIT ([LICENSE](LICENSE)): usatelo pure come base per altri
portatili con sensori Goodix dietro la casella dell'EC. Le parti di terzi qui sopra mantengono le loro licenze
(LGPL per il matcher).
