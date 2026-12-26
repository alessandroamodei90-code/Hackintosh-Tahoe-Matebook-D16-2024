# Trasferimento file Android

App per macOS che copia file fra un telefono Android e il Mac con il cavo USB.
Usa il protocollo MTP tramite i componenti già presenti in macOS: non serve installare altro, né attivare il debug USB.

## Compilare
- `./build.sh` compila l'app e la installa in Applicazioni
- `./build.sh in <cartella>` la compila in quella cartella, senza installarla
- `./build.sh prove` esegue le prove con un telefono simulato
- `./build.sh telefono` esegue le prove con il telefono collegato (chiudi prima l'app). Crea una cartella "Prova Trasferimento …" e alla fine elimina solo quella
- `./build.sh demo` crea una versione dimostrativa con un telefono simulato

Nome e identificativo dell'app si cambiano nelle prime righe di `build.sh`.

## Comandi Rapidi
- "Stato del telefono": nome e spazio libero
- "Copia sul telefono": file in Download, Immagini, Documenti, Musica o Filmati. Se un nome esiste già tiene entrambi i file
- "Copia foto recenti sul Mac": foto e video degli ultimi giorni in Download, cartella "Foto dal telefono". Salta quelli già presenti

Compaiono dopo la prima apertura dell'app. Servono Xcode completo e un certificato "Apple Development" (basta un Apple ID gratuito).
Le copie sono state provate solo con il telefono simulato.

## Com'è fatta
- `Sorgenti/USB`: accesso al cavo (C, IOKit)
- `Sorgenti/Motore`: protocollo MTP e copia dei file
- `Sorgenti/Interfaccia`: finestra (SwiftUI e AppKit)
- `Sorgenti/Demo`, `Prove`: telefono simulato e prove automatiche

## Da sapere
- Il telefono parla con un programma alla volta: quest'app e quella di Google (Android File Transfer) non possono usarlo insieme.
- La richiesta MTP standard di annullamento blocca il Pixel 9a. Perciò i file oltre 4 MB si inviano senza dichiararne
  la dimensione, così l'invio si può chiudere in anticipo.
- Se il telefono smette di rispondere, l'app ripristina da sola il collegamento, come staccando e riattaccando il cavo.
- Con la variabile `TRASFERIMENTO_TRACCIA=1` si vede il dialogo USB passo per passo.
- Viene usato un solo telefono per volta.
