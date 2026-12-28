#include "hw.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <net/route.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <stdlib.h>
#include <string.h>

// ---- SMC ----
typedef struct {
    uint32_t key; uint8_t vers[8]; uint8_t limits[16];
    uint32_t size, type; uint8_t attr, pad[3];
    uint8_t result, status, cmd, pad2; uint32_t data32; uint8_t bytes[32];
} SMCParam; // 80 byte
_Static_assert(sizeof(SMCParam) == 80, "layout SMC");

static io_connect_t smc;

static bool smc_call(SMCParam *in, SMCParam *out) {
    size_t n = sizeof(*out);
    memset(out, 0, n);
    return IOConnectCallStructMethod(smc, 2, in, sizeof(*in), out, &n) == KERN_SUCCESS && out->result == 0;
}

static int hexval(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    return -1;
}

bool hw_smc_read(const char *key, double *value) {
    if (strlen(key) != 4) return false;
    if (!smc) {
        io_service_t s = IOServiceGetMatchingService(0, IOServiceMatching("AppleSMC"));
        if (!s) return false;
        kern_return_t r = IOServiceOpen(s, mach_task_self(), 0, &smc);
        IOObjectRelease(s);
        if (r != KERN_SUCCESS) { smc = 0; return false; }
    }
    SMCParam in = {0}, out;
    in.key = (uint32_t)(uint8_t)key[0] << 24 | (uint8_t)key[1] << 16 | (uint8_t)key[2] << 8 | (uint8_t)key[3];
    in.cmd = 9;
    if (!smc_call(&in, &out)) return false;
    uint32_t size = out.size, type = out.type;
    in.size = size; in.cmd = 5;
    if (!smc_call(&in, &out)) return false;
    char t[4] = { type >> 24, type >> 16, type >> 8, type };
    const uint8_t *b = out.bytes;
    if (!memcmp(t, "flt ", 4) && size == 4) { float f; memcpy(&f, b, 4); *value = f; return true; }
    if (!memcmp(t, "ui", 2) && size <= 4) {
        uint32_t v = 0; for (uint32_t i = 0; i < size; i++) v = v << 8 | b[i];
        *value = v; return true;
    }
    // Virgola fissa: spXY / fpXY, Y = bit frazionari
    if (size == 2 && (t[0] == 's' || t[0] == 'f') && t[1] == 'p' && hexval(t[3]) >= 0) {
        uint16_t raw = (uint16_t)(b[0] << 8 | b[1]);
        double v = t[0] == 's' ? (double)(int16_t)raw : (double)raw;
        *value = v / (double)(1 << hexval(t[3]));
        return true;
    }
    return false;
}

// ---- Ventole Huawei ----
int hw_fans_read(double rpm[2]) {
    io_service_t s = IOServiceGetMatchingService(0, IOServiceMatching("SogliaBatteria"));
    if (!s) return 0;
    int n = 0;
    const void *k = CFSTR("ReadFans"), *v = kCFBooleanTrue;
    CFDictionaryRef d = CFDictionaryCreate(NULL, &k, &v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    // Una versione vecchia del kext risponde "non supportato" senza fare nulla.
    if (d && IORegistryEntrySetCFProperties(s, d) == KERN_SUCCESS) {
        CFStringRef names[2] = { CFSTR("Fan0RPM"), CFSTR("Fan1RPM") };
        for (int i = 0; i < 2; i++) {
            CFTypeRef x = IORegistryEntryCreateCFProperty(s, names[i], NULL, 0);
            int32_t r = -1;
            bool ok = x && CFGetTypeID(x) == CFNumberGetTypeID() && CFNumberGetValue(x, kCFNumberSInt32Type, &r) && r >= 0;
            if (x) CFRelease(x);
            if (!ok) break;
            rpm[n++] = r;
        }
    }
    if (d) CFRelease(d);
    IOObjectRelease(s);
    return n;
}

bool hw_board_temps(double t[6]) {
    CFStringRef names[6] = { CFSTR("TempBattery"), CFSTR("TempMemory"), CFSTR("TempCharger"), CFSTR("TempUSBC"), CFSTR("TempKeyboard"), CFSTR("TempAirOut") };
    for (int i = 0; i < 6; i++) t[i] = __builtin_nan("");
    io_service_t s = IOServiceGetMatchingService(0, IOServiceMatching("SogliaBatteria"));
    if (!s) return false;
    const void *k = CFSTR("ReadTemps"), *v = kCFBooleanTrue;
    CFDictionaryRef d = CFDictionaryCreate(NULL, &k, &v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    bool ok = d && IORegistryEntrySetCFProperties(s, d) == KERN_SUCCESS;
    for (int i = 0; ok && i < 6; i++) {
        CFTypeRef x = IORegistryEntryCreateCFProperty(s, names[i], NULL, 0);
        int32_t n;
        if (x && CFGetTypeID(x) == CFNumberGetTypeID() && CFNumberGetValue(x, kCFNumberSInt32Type, &n)) t[i] = n;
        if (x) CFRelease(x);
    }
    if (d) CFRelease(d);
    IOObjectRelease(s);
    return ok;
}

// ---- SMART NVMe ----
#pragma pack(push, 1)
typedef struct {
    uint8_t critical, temp[2], spare, spareThresh, used, rsvd[26];
    uint8_t dataRead[16], dataWritten[16], hostReads[16], hostWrites[16], busy[16];
    uint8_t powerCycles[16], powerOnHours[16], rest[512 - 144];
} SmartLog;
#pragma pack(pop)
_Static_assert(sizeof(SmartLog) == 512, "layout SMART");

typedef struct {
    IUNKNOWN_C_GUTS;
    UInt16 version, revision;
    IOReturn (*SMARTReadData)(void *self, SmartLog *log);
} NVMeSMART;

static double le128(const uint8_t *p) {
    double v = 0; for (int i = 15; i >= 0; i--) v = v * 256 + p[i]; return v;
}

// L'accesso SMART è esclusivo: si apre e si rilascia a ogni lettura, così
// altre app (es. Stats) possono leggerlo.
bool hw_nvme_read(hw_nvme *o) {
    CFMutableDictionaryRef match = CFDictionaryCreateMutable(0, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef props = CFDictionaryCreateMutable(0, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(props, CFSTR("NVMe SMART Capable"), kCFBooleanTrue);
    CFDictionarySetValue(match, CFSTR(kIOPropertyMatchKey), props);
    CFRelease(props);
    io_service_t s = IOServiceGetMatchingService(0, match); // consuma match
    if (!s) return false;
    CFUUIDRef type = CFUUIDGetConstantUUIDWithBytes(0, 0xAA,0x0F,0xA6,0xF9,0xC2,0xD6,0x45,0x7F,0xB1,0x0B,0x59,0xA1,0x32,0x53,0x29,0x2F);
    CFUUIDRef iid = CFUUIDGetConstantUUIDWithBytes(0, 0xCC,0xD1,0xDB,0x19,0xFD,0x9A,0x4D,0xAF,0xBF,0x95,0x12,0x45,0x4B,0x23,0x0A,0xB6);
    IOCFPlugInInterface **plug = NULL; SInt32 score = 0;
    kern_return_t r = IOCreatePlugInInterfaceForService(s, type, kIOCFPlugInInterfaceID, &plug, &score);
    IOObjectRelease(s);
    if (r != KERN_SUCCESS || !plug) return false;
    NVMeSMART **smart = NULL;
    (*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(iid), (LPVOID *)&smart);
    SmartLog log; memset(&log, 0, sizeof log);
    bool ok = smart && (*smart)->SMARTReadData(smart, &log) == kIOReturnSuccess;
    if (smart) (*smart)->Release(smart);
    IODestroyPlugInInterface(plug);
    int kelvin = log.temp[0] | log.temp[1] << 8;
    if (!ok || kelvin == 0) return false;
    o->tempC = kelvin - 273; o->percentUsed = log.used; o->spare = log.spare;
    o->tbRead = le128(log.dataRead) * 512000 / 1e12;
    o->tbWritten = le128(log.dataWritten) * 512000 / 1e12;
    o->hours = le128(log.powerOnHours); o->cycles = le128(log.powerCycles);
    return true;
}

// ---- Rete ----
bool hw_net_bytes(uint64_t *rx, uint64_t *tx) {
    int mib[6] = { CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0 };
    size_t len = 0;
    if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0) return false;
    len += 4096;
    char *buf = malloc(len);
    if (!buf) return false;
    if (sysctl(mib, 6, buf, &len, NULL, 0) < 0) { free(buf); return false; }
    *rx = *tx = 0;
    for (char *p = buf; p < buf + len;) {
        struct if_msghdr *h = (struct if_msghdr *)p;
        if (h->ifm_msglen == 0) break;
        if (h->ifm_type == RTM_IFINFO2) {
            struct if_msghdr2 *m = (struct if_msghdr2 *)p;
            struct sockaddr_dl *dl = (struct sockaddr_dl *)(m + 1);
            if (dl->sdl_nlen >= 2 && !strncmp(dl->sdl_data, "en", 2)) {
                *rx += m->ifm_data.ifi_ibytes; *tx += m->ifm_data.ifi_obytes;
            }
        }
        p += h->ifm_msglen;
    }
    free(buf);
    return true;
}

// ---- Frequenza CPU e uso GPU (IOReport) ----
// APERF conta i cicli reali, MPERF quelli alla frequenza TSC, entrambi solo a core
// attivo: APERF/MPERF * TSC è la frequenza media effettiva.
#include <dlfcn.h>
#include <stdio.h>
#include <mach/mach_time.h>

static CFStringRef (*rep_name)(CFDictionaryRef);
static CFStringRef (*rep_group)(CFDictionaryRef);
static int64_t (*rep_value)(CFDictionaryRef, int);
static CFDictionaryRef (*rep_sample)(void *, CFMutableDictionaryRef, CFTypeRef);
static void *rep_sub;
static CFMutableDictionaryRef rep_channels;
static double tsc_ghz;

static bool perf_wanted(CFDictionaryRef ch) {
    CFStringRef g = rep_group(ch), n = rep_name(ch);
    if (!g || !n) return false;
    if (CFEqual(g, CFSTR("GPU C-States"))) return true;
    return CFEqual(g, CFSTR("pmtelemetry_cpu")) &&
        (CFStringHasSuffix(n, CFSTR("_ENERGY_STATUS")) || CFEqual(n, CFSTR("MSR_IA32_PKG_POWER_SKU_UNIT")) ||
         CFStringHasPrefix(n, CFSTR("MSR_IA32_ACNT ")) || CFStringHasPrefix(n, CFSTR("MSR_IA32_MCNT ")));
}

// Contatore di energia -> watt medi; gestisce il riavvolgimento a 32 bit.
static double watts(int64_t now, int64_t last, double unit, double dt) {
    double d = (double)(now - last);
    if (d < 0) d += 4294967296.0;
    double w = d * unit / dt;
    return unit > 0 && dt > 0.2 && d > 0 && w < 500 ? w : -1;
}

static bool perf_open(void) {
    void *h = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY);
    if (!h) return false;
    CFMutableDictionaryRef (*all)(uint64_t, uint64_t) = dlsym(h, "IOReportCopyAllChannels");
    void *(*subscribe)(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef) = dlsym(h, "IOReportCreateSubscription");
    rep_name = dlsym(h, "IOReportChannelGetChannelName");
    rep_group = dlsym(h, "IOReportChannelGetGroup");
    rep_value = dlsym(h, "IOReportSimpleGetIntegerValue");
    rep_sample = dlsym(h, "IOReportCreateSamples");
    if (!all || !subscribe || !rep_name || !rep_group || !rep_value || !rep_sample) return false;
    uint64_t hz = 0; size_t n = sizeof hz;
    if (sysctlbyname("machdep.tsc.frequency", &hz, &n, NULL, 0) == 0) tsc_ghz = hz / 1e9;

    CFDictionaryRef every = all(0, 0);
    if (!every) return false;
    CFArrayRef src = CFDictionaryGetValue(every, CFSTR("IOReportChannels"));
    CFMutableArrayRef keep = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; src && i < CFArrayGetCount(src); i++) {
        CFDictionaryRef ch = CFArrayGetValueAtIndex(src, i);
        if (perf_wanted(ch)) CFArrayAppendValue(keep, ch);
    }
    if (CFArrayGetCount(keep) > 0) {
        CFMutableDictionaryRef want = CFDictionaryCreateMutableCopy(NULL, 0, every);
        CFDictionarySetValue(want, CFSTR("IOReportChannels"), keep);
        rep_sub = subscribe(NULL, want, &rep_channels, 0, NULL);
        CFRelease(want);
    }
    CFRelease(keep); CFRelease(every);
    return rep_sub != NULL;
}

bool hw_perf_read(hw_perf *o) {
    static bool opened, ok;
    static int64_t lastA[64], lastM[64], lastRC6, lastRC;
    static bool primed;
    static int64_t lastE[3]; static double lastT;
    memset(o, 0, sizeof *o);
    o->gpuBusy = o->pkgW = o->coreW = o->gpuW = -1;
    if (!opened) { opened = true; ok = perf_open(); }
    if (!ok) return false;
    CFDictionaryRef s = rep_sample(rep_sub, rep_channels, NULL);
    if (!s) return false;
    int64_t a[64] = {0}, m[64] = {0}, rc6 = 0, rc = 0, e[3] = {0};
    double unit = 0;
    mach_timebase_info_data_t tb; mach_timebase_info(&tb);
    double t = (double)mach_absolute_time() * tb.numer / tb.denom / 1e9;
    int cpus = 0;
    CFArrayRef list = CFDictionaryGetValue(s, CFSTR("IOReportChannels"));
    for (CFIndex i = 0; list && i < CFArrayGetCount(list); i++) {
        CFDictionaryRef ch = CFArrayGetValueAtIndex(list, i);
        char name[96]; int cpu; CFStringRef n = rep_name(ch);
        if (!n || !CFStringGetCString(n, name, sizeof name, kCFStringEncodingUTF8)) continue;
        int64_t v = rep_value(ch, 0);
        if (sscanf(name, "MSR_IA32_ACNT %d", &cpu) == 1 && cpu >= 0 && cpu < 64) { a[cpu] = v; if (cpu >= cpus) cpus = cpu + 1; }
        else if (sscanf(name, "MSR_IA32_MCNT %d", &cpu) == 1 && cpu >= 0 && cpu < 64) m[cpu] = v;
        else if (!strcmp(name, "MSR_IA32_PKG_ENERGY_STATUS")) e[0] = v;
        else if (!strcmp(name, "MSR_IA32_PP0_ENERGY_STATUS")) e[1] = v;
        else if (!strcmp(name, "MSR_IA32_PP1_ENERGY_STATUS")) e[2] = v;
        else if (!strcmp(name, "MSR_IA32_PKG_POWER_SKU_UNIT")) unit = 1.0 / (double)(1 << ((v >> 8) & 31)); // joule
        else if (!strncmp(name, "RC", 2)) { rc += v; if (!strcmp(name, "RC6")) rc6 = v; }
    }
    CFRelease(s);
    if (primed) {
        double sa = 0, sm = 0;
        for (int i = 0; i < cpus; i++) {
            double da = a[i] - lastA[i], dm = m[i] - lastM[i];
            if (da <= 0 || dm <= 0) continue;
            double f = da / dm * tsc_ghz;
            if (f < 0.05 || f > 8) continue; // contatori azzerati (es. dopo lo stop)
            o->ghz[i] = f; o->active[i] = dm; sa += da; sm += dm;
            if (f > o->maxGHz) o->maxGHz = f;
        }
        if (sm > 0) o->avgGHz = sa / sm * tsc_ghz;
        o->pkgW = watts(e[0], lastE[0], unit, t - lastT);
        o->coreW = watts(e[1], lastE[1], unit, t - lastT);
        o->gpuW = watts(e[2], lastE[2], unit, t - lastT);
        double dt = rc - lastRC, d6 = rc6 - lastRC6;
        if (dt > 0 && d6 >= 0 && d6 <= dt) o->gpuBusy = (dt - d6) / dt * 100;
    }
    o->cpus = cpus;
    memcpy(lastA, a, sizeof a); memcpy(lastM, m, sizeof m);
    memcpy(lastE, e, sizeof e); lastT = t;
    lastRC = rc; lastRC6 = rc6;
    bool was = primed; primed = true;
    return was;
}

// ---- Frequenza reale della GPU (WhateverXe, proprietà N97GTPowerSample) ----
// 16 valori a 64 bit: [1] valido, [3] RPSTAT1 (bit 19:11, passi di 50/3 MHz), [11] letture già fatte dall'avvio, sempre 0 se non c'è un limite.
bool hw_gpu_mhz(double *mhz, bool *limited) {
    static io_service_t node; static bool searched, finished;
    if (finished) return false;
    if (!searched) {
        searched = true;
        io_iterator_t it;
        if (IORegistryCreateIterator(0, kIOServicePlane, kIORegistryIterateRecursively, &it) != KERN_SUCCESS) return false;
        for (io_service_t s; !node && (s = IOIteratorNext(it)); ) {
            io_name_t cls;
            if (IOObjectGetClass(s, cls) == KERN_SUCCESS && !strcmp(cls, "AppleIntelFramebufferController")) node = s;
            else IOObjectRelease(s);
        }
        IOObjectRelease(it);
    }
    if (!node) return false;
    CFTypeRef d = IORegistryEntryCreateCFProperty(node, CFSTR("N97GTPowerSample"), NULL, 0);
    if (!d) return false;
    uint64_t q[16] = {0};
    bool ok = CFGetTypeID(d) == CFDataGetTypeID() && CFDataGetLength(d) >= (CFIndex)sizeof q;
    if (ok) memcpy(q, CFDataGetBytePtr(d), sizeof q);
    CFRelease(d);
    if (!ok || (q[0] != 285 && q[0] != 1285)) { finished = true; return false; }
    *limited = q[11] > 0;
    if (q[11] >= 450) finished = true;
    if (q[1] != 1) return false;
    *mhz = (double)((q[3] >> 11) & 511) * 50 / 3;
    return true;
}
