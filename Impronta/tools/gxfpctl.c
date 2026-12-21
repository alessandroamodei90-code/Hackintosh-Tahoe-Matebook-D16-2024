// gxfpctl — diagnosi del lettore GXFP5130 tramite GXFP5130.kext. Da eseguire con sudo.
//   sudo gxfpctl info            stato del kext, GPIO, indirizzo casella postale
//   sudo gxfpctl peek [off] [n]  legge n byte della casella postale (default 0x200, 64). Solo lettura.
//   sudo gxfpctl irq             legge il livello attuale del GPIO di interrupt
//   sudo gxfpctl version         primo contatto: chiede la versione firmware (serve -gxfpwrite)
// Compila: clang -O2 -Wall -framework IOKit -framework CoreFoundation -o gxfpctl gxfpctl.c
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { kSelGetInfo = 0, kSelReadWindow, kSelWriteFrame, kSelSetReadDone, kSelPulseReadDone, kSelWaitIrq };

static io_connect_t open_dev(void) {
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("GXFP5130"));
    if (!s) { fprintf(stderr, "GXFP5130.kext non caricato (o lettore disattivato nel BIOS)\n"); exit(2); }
    io_connect_t c = 0;
    kern_return_t r = IOServiceOpen(s, mach_task_self(), 0, &c);
    IOObjectRelease(s);
    if (r) { fprintf(stderr, "apertura fallita (0x%x): serve sudo\n", r); exit(3); }
    return c;
}

static void hexdump(const unsigned char *p, size_t n, unsigned base) {
    for (size_t i = 0; i < n; i += 16) {
        printf("%04zx: ", base + i);
        for (size_t j = 0; j < 16 && i + j < n; j++) printf("%02x ", p[i + j]);
        printf("\n");
    }
}

static const char *lvl(uint64_t v) { return v == 0 ? "basso" : v == 1 ? "alto" : "non letto"; }

// ---- Protocollo (come gxfp_goodix_proto.c / gxfp_mp_proto.c / gxfp_espi_tx.c di Linux)

static uint16_t g_seq = 0x8881;   // GXFP_ESPI_SEQ16_INIT; il primo invio usa 0x8882

// Corpo Goodix: [cmd, len16 = 1 + payload, payload..., checksum = 0xAA - somma]
static size_t goodix_body(uint8_t cmd, const uint8_t *pl, size_t n, uint8_t *out) {
    uint16_t decl = (uint16_t)(1 + n);
    uint32_t sum = cmd + (decl & 0xff) + (decl >> 8);
    out[0] = cmd; out[1] = decl & 0xff; out[2] = decl >> 8;
    for (size_t i = 0; i < n; i++) { out[3 + i] = pl[i]; sum += pl[i]; }
    out[3 + n] = (uint8_t)(0xaa - (uint8_t)sum);
    return 4 + n;
}

// Trama completa per la casella postale: eSPI [F0, len16, ck, seq16, 0, 0] + MP [A0, len16, ck] + corpo, allineata a 8
static size_t espi_frame(uint8_t cmd, const uint8_t *pl, size_t n, uint8_t *out, size_t cap) {
    uint8_t body[512], mp[520];
    size_t bl = goodix_body(cmd, pl, n, body);
    mp[0] = 0xA0; mp[1] = bl & 0xff; mp[2] = bl >> 8; mp[3] = (uint8_t)(mp[0] + mp[1] + mp[2]);
    memcpy(mp + 4, body, bl);
    size_t ml = 4 + bl, tl = (8 + ml + 7) & ~(size_t)7;
    if (tl > cap) return 0;
    memset(out, 0, tl);
    out[0] = 0xF0; out[1] = ml & 0xff; out[2] = ml >> 8; out[3] = (uint8_t)(out[0] + out[1] + out[2]);
    g_seq++;
    out[4] = g_seq & 0xff; out[5] = g_seq >> 8;
    memcpy(out + 8, mp, ml);
    return tl;
}

// Legge la risposta dalla finestra 0x200 (pacchetti corti: un solo blocco) e fa l'impulso read-done.
// Ritorna la lunghezza del corpo Goodix in body (cmd, len16, payload, ck) oppure 0.
static size_t read_reply(io_connect_t c, uint8_t *body, size_t cap, int verbose) {
    uint8_t rx[0xE00]; size_t sz = sizeof(rx);
    uint64_t in[2] = {0x200, sizeof(rx)};
    kern_return_t r = IOConnectCallMethod(c, 1 /*kSelReadWindow*/, in, 2, NULL, 0, NULL, NULL, rx, &sz);
    IOConnectCallScalarMethod(c, 4 /*kSelPulseReadDone*/, NULL, 0, NULL, NULL);
    if (r) { fprintf(stderr, "  lettura fallita 0x%x\n", r); return 0; }
    if (verbose) { printf("  risposta grezza:\n"); hexdump(rx, 48, 0x200); }
    uint8_t t = rx[0] >> 4; uint16_t ml = rx[1] | rx[2] << 8;
    if ((t != 0xA && t != 0xB && t != 0xC) || (uint8_t)(rx[0] + rx[1] + rx[2]) != rx[3] || 4 + ml > sizeof(rx)) {
        if (verbose) printf("  intestazione MP non valida\n");
        return 0;
    }
    if (ml > cap) return 0;
    memcpy(body, rx + 4, ml);
    return ml;
}

static int goodix_ok(const uint8_t *b, size_t n) {
    if (n < 4) return 0;
    uint16_t decl = b[1] | b[2] << 8;
    if (decl < 1 || 3 + decl > n) return 0;
    uint32_t sum = b[0] + b[1] + b[2];
    for (size_t i = 0; i < (size_t)decl - 1; i++) sum += b[3 + i];
    return b[3 + decl - 1] == (uint8_t)(0xaa - (uint8_t)sum);
}

// Invia cmd e aspetta una risposta con comando expect (fino a 8 tentativi, 15 ms fra uno e l'altro)
static size_t xfer(io_connect_t c, uint8_t cmd, const uint8_t *pl, size_t n, uint8_t expect,
                   uint8_t *body, size_t cap, int verbose) {
    uint8_t tx[0x208];
    for (int t = 1; t <= 8; t++) {
        size_t tl = espi_frame(cmd, pl, n, tx, sizeof(tx));   // come Linux: nuova sequenza a ogni invio
        if (!tl) return 0;
        if (verbose && t == 1) { printf("  invio (%zu byte):\n", tl); hexdump(tx, tl, 0); }
        kern_return_t r = IOConnectCallStructMethod(c, 2 /*kSelWriteFrame*/, tx, tl, NULL, NULL);
        if (r) { fprintf(stderr, "  scrittura rifiutata 0x%x (manca il boot-arg -gxfpwrite?)\n", r); return 0; }
        usleep(1000);
        size_t bl = read_reply(c, body, cap, verbose && t == 1);
        if (bl && goodix_ok(body, bl) && body[0] == expect) {
            printf("  risposta 0x%02x valida al tentativo %d\n", expect, t);
            return bl;
        }
        if (bl) printf("  tentativo %d: ricevuto comando 0x%02x%s\n", t, body[0], goodix_ok(body, bl) ? "" : " (checksum errato)");
        else printf("  tentativo %d: nessuna risposta valida\n", t);
        usleep(15000);
    }
    return 0;
}

int main(int argc, char **argv) {
    const char *cmd = argc > 1 ? argv[1] : "info";
    io_connect_t c = open_dev();
    kern_return_t r;

    if (!strcmp(cmd, "info")) {
        uint64_t o[7] = {0}; uint32_t n = 7;
        r = IOConnectCallScalarMethod(c, kSelGetInfo, NULL, 0, o, &n);
        if (r) { fprintf(stderr, "info fallita 0x%x\n", r); return 1; }
        printf("casella postale : 0x%llx (%llu byte)\n", o[0], o[1]);
        printf("GPIO via ACPI   : %s\n", o[6] == 1 ? "si (SSDT-GXFP)" : "NO (manca SSDT-GXFP.aml?)");
        printf("interrupt       : %s\n", lvl(o[2]));
        printf("write-done      : %s\n", lvl(o[3]));
        printf("read-done       : %s\n", lvl(o[4]));
        printf("scritture       : %s\n", o[5] ? "PERMESSE (-gxfpwrite)" : "bloccate");
    } else if (!strcmp(cmd, "peek")) {
        uint64_t in[2] = { argc > 2 ? strtoull(argv[2], 0, 0) : 0x200, argc > 3 ? strtoull(argv[3], 0, 0) : 64 };
        if ((in[0] | in[1]) & 7 || in[1] == 0 || in[1] > 4096) { fprintf(stderr, "offset e lunghezza: multipli di 8, max 4096\n"); return 1; }
        unsigned char *buf = calloc(1, in[1]); size_t sz = in[1];
        r = IOConnectCallMethod(c, kSelReadWindow, in, 2, NULL, 0, NULL, NULL, buf, &sz);
        if (r) { fprintf(stderr, "lettura fallita 0x%x\n", r); return 1; }
        hexdump(buf, sz, (unsigned)in[0]);
        free(buf);
    } else if (!strcmp(cmd, "irq")) {
        uint64_t in[2] = {1, 0}, o[2] = {0}; uint32_t n = 2;
        r = IOConnectCallScalarMethod(c, kSelWaitIrq, in, 2, o, &n);
        printf("interrupt: %s\n", lvl(o[0]));
    } else if (!strcmp(cmd, "version")) {
        // Primo contatto: GXFP_CMD_FIRMWARE_VERSION (0xA8) con payload {0x01}, come gxfp_cmd_version.c
        uint8_t pl[] = {0x01}, body[0xE00];
        printf("Richiesta versione firmware (0xA8)...\n");
        size_t bl = xfer(c, 0xA8, pl, 1, 0xA8, body, sizeof(body), 1);
        if (!bl) { printf("Nessuna risposta valida.\n"); return 1; }
        uint16_t decl = body[1] | body[2] << 8;
        char ver[64] = {0};
        for (size_t i = 0; i + 1 < sizeof(ver) && i < (size_t)decl - 1; i++) {
            uint8_t ch = body[3 + i];
            if (ch < 0x20 || ch > 0x7e) break;
            ver[i] = (char)ch;
        }
        printf("Payload (%u byte):\n", decl - 1); hexdump(body + 3, decl - 1 > 64 ? 64 : decl - 1, 0);
        printf("Firmware: %s\n", ver[0] ? ver : "(non leggibile)");
    } else {
        fprintf(stderr, "uso: sudo gxfpctl info | peek [off] [n] | irq | version\n");
        return 1;
    }
    IOServiceClose(c);
    return 0;
}
