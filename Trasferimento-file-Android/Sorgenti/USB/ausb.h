// Accesso USB minimo, basato su IOKit (già incluso in macOS).
#ifndef AUSB_H
#define AUSB_H
#include <stdint.h>
#include <stdbool.h>

typedef struct {
    uint64_t interfaceID;   // 0 se il dispositivo non offre MTP in questo momento
    uint64_t deviceID;
    uint16_t vendor, product;
    char vendorName[128];
    char productName[128];
    char serial[128];
    char owner[128];        // chi sta già usando l'interfaccia, es. "pid 12, nome"
} ausb_device;

typedef struct ausb_handle ausb_handle;

// Elenca i telefoni: prima quelli con MTP, poi quelli di marche note ma senza MTP attivo.
int ausb_scan(ausb_device *out, int max);

// Restituiscono 0 se va bene, altrimenti un codice IOReturn.
int ausb_open(uint64_t interfaceID, ausb_handle **out);
void ausb_close(ausb_handle *h);
int ausb_max_packet(ausb_handle *h);
int ausb_read(ausb_handle *h, void *buf, uint32_t len, uint32_t timeout_ms, uint32_t *actual);
int ausb_write(ausb_handle *h, const void *buf, uint32_t len, uint32_t timeout_ms);
int ausb_control(ausb_handle *h, uint8_t type, uint8_t request, void *buf, uint16_t len, uint16_t *actual);
void ausb_clear_halts(ausb_handle *h);

// Come staccare e riattaccare il cavo. Dopo, l'interfaccia ha un nuovo identificativo.
int ausb_replug(uint64_t deviceID);

bool ausb_is_timeout(int err);
bool ausb_is_gone(int err);
bool ausb_is_busy(int err);

// Chiama cb sulla coda principale a ogni collegamento o scollegamento USB.
void ausb_watch(void (*cb)(void));
#endif
