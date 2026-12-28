#include <stdint.h>
#include <stdbool.h>
/// Legge una chiave SMC numerica. Restituisce false se la chiave non esiste.
bool hw_smc_read(const char *key, double *out);
/// Giri delle ventole dal kext SogliaBatteria (1.1 o successivo). Restituisce quante ne ha lette, 0 se non risponde.
int hw_fans_read(double rpm[2]);
/// Temperature interne dallo stesso kext, nell'ordine: batteria, RAM, circuito di ricarica, USB-C, tastiera, uscita aria. NAN se manca.
bool hw_board_temps(double t[6]);
typedef struct { double tempC; int percentUsed; int spare; double tbWritten, tbRead; double hours, cycles; } hw_nvme;
bool hw_nvme_read(hw_nvme *out);
/// Byte totali (contatori a 64 bit) delle interfacce fisiche en*.
bool hw_net_bytes(uint64_t *rx, uint64_t *tx);
typedef struct {
    int cpus; double ghz[64], active[64]; // active: peso, proporzionale al tempo di attività
    double avgGHz, maxGHz, gpuBusy;
    double pkgW, coreW, gpuW;             // medie dall'ultima chiamata, -1 se mancano
} hw_perf;
/// Frequenza media di ogni CPU logica (mentre era attiva) e uso GPU dall'ultima chiamata.
/// ghz[i] = 0 se non misurabile; avgGHz = 0 e gpuBusy = -1 se la fonte manca.
bool hw_perf_read(hw_perf *out);
/// Frequenza reale della GPU in MHz dal driver WhateverXe, 0 se in quel momento dorme. Restituisce false se manca.
/// Alcune versioni del driver concedono 512 letture per avvio: allora limited diventa true e qui ci si ferma a 450.
bool hw_gpu_mhz(double *mhz, bool *limited);
