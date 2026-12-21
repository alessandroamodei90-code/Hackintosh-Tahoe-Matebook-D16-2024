// GXFP5130.kext — vedi GXFP5130.hpp.
// Trasporto ricavato da Void755/gxfp_linux_driver e Metrohan/gxfp5130-linux (GPL-2.0),
// riscritto per IOKit. Scritture al sensore solo con boot-arg -gxfpwrite.
#include "GXFP5130.hpp"
#include <IOKit/IOLib.h>
#include <libkern/OSAtomic.h>
#include <pexpert/pexpert.h>

#define LOG(fmt, ...) IOLog("GXFP5130: " fmt "\n", ##__VA_ARGS__)

OSDefineMetaClassAndStructors(GXFP5130, IOService)
OSDefineMetaClassAndStructors(GXFP5130Client, IOUserClient)

static IOPMPowerState gPowerStates[2] = {
    {1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
    {1, kIOPMPowerOn, kIOPMPowerOn, kIOPMPowerOn, 0, 0, 0, 0, 0, 0, 0, 0},
};

// ---------------------------------------------------------------- GPIO via ACPI
// I metodi stanno sotto \_SB.SPBA grazie a SSDT-GXFP.aml (macOS non lascia valutare
// i metodi globali \_SB.SGOV/GGIV da un dispositivo). Ogni metodo e' legato a un solo pin.

IOReturn GXFP5130::gpioCall(const char *method, UInt32 *val, bool withValue, UInt32 value) {
    if (!acpi) return kIOReturnNotReady;
    OSNumber *a = withValue ? OSNumber::withNumber(value, 32) : nullptr;
    OSObject *params[1] = {a};
    UInt32 tmp = 0;
    IOReturn r = acpi->evaluateInteger(method, val ? val : &tmp, withValue ? params : nullptr, withValue ? 1 : 0);
    OSSafeReleaseNULL(a);
    return r;
}

IOReturn GXFP5130::gpioSetWriteDone(UInt32 v) { return gpioCall("GFWD", nullptr, true, v ? 1 : 0); }
IOReturn GXFP5130::gpioSetReadDone(UInt32 v)  { return gpioCall("GFRD", nullptr, true, v ? 1 : 0); }
IOReturn GXFP5130::gpioGetIrq(UInt32 *v)      { return gpioCall("GFIR", v, false, 0); }
IOReturn GXFP5130::gpioGetWriteDone(UInt32 *v){ return gpioCall("GFWO", v, false, 0); }
IOReturn GXFP5130::gpioGetReadDone(UInt32 *v) { return gpioCall("GFRO", v, false, 0); }

void GXFP5130::probeGpio() {
    gpioOk = acpi && acpi->validateObject("GFIR") == kIOReturnSuccess
                  && acpi->validateObject("GFWD") == kIOReturnSuccess
                  && acpi->validateObject("GFRD") == kIOReturnSuccess;
    UInt32 v = 0xFF;
    if (gpioOk && gpioGetIrq(&v) != kIOReturnSuccess) gpioOk = false;
    setProperty("GXFPGpioPath", gpioOk ? "SSDT-GXFP" : "none (manca SSDT-GXFP.aml?)");
}

// ---------------------------------------------------------------- ciclo di vita

bool GXFP5130::start(IOService *provider) {
    if (!IOService::start(provider)) return false;
    acpi = OSDynamicCast(IOACPIPlatformDevice, provider);
    if (!acpi) return false;

    lock = IOLockAlloc();
    if (!lock) return false;

    map = provider->mapDeviceMemoryWithIndex(0, kIOMapInhibitCache);
    if (!map || map->getLength() < kMailboxSize) {
        LOG("casella postale non mappabile");
        OSSafeReleaseNULL(map);
        return false;
    }
    mmio = reinterpret_cast<volatile UInt8 *>(map->getVirtualAddress());
    phys = map->getPhysicalAddress();

    char dummy[8];
    writesAllowed = PE_parse_boot_argn("-gxfpwrite", dummy, sizeof(dummy));
    probeGpio();

    UInt32 irq = 0xFF, wd = 0xFF, rd = 0xFF;
    if (gpioOk) {
        gpioGetIrq(&irq);
        gpioGetWriteDone(&wd);
        gpioGetReadDone(&rd);
        if (writesAllowed) {   // come Linux al probe: entrambe le uscite basse
            gpioSetWriteDone(0);
            gpioSetReadDone(0);
        }
    }
    setProperty("GXFPMailboxPhys", (unsigned long long)phys, 64);
    setProperty("GXFPWritesAllowed", writesAllowed);
    setProperty("GXFPIrqLevelAtStart", irq, 32);
    setProperty("GXFPWriteDoneAtStart", wd, 32);
    setProperty("GXFPReadDoneAtStart", rd, 32);
    LOG("pronto: mailbox %#llx, gpio %s, irq=%u wd=%u rd=%u, scritture %s",
        (unsigned long long)phys, gpioOk ? "si" : "NO",
        irq, wd, rd, writesAllowed ? "PERMESSE" : "bloccate");

    PMinit();
    provider->joinPMtree(this);
    registerPowerDriver(this, gPowerStates, 2);

    registerService();
    return true;
}

void GXFP5130::stop(IOService *provider) {
    if (lock) IOLockLock(lock);
    if (writesAllowed && gpioOk) {
        gpioSetWriteDone(0);
        gpioSetReadDone(0);
    }
    mmio = nullptr;
    OSSafeReleaseNULL(map);
    if (lock) IOLockUnlock(lock);
    PMstop();
    if (lock) { IOLockFree(lock); lock = nullptr; }
    IOService::stop(provider);
}

IOReturn GXFP5130::setPowerState(unsigned long state, IOService *) {
    if (lock) IOLockLock(lock);
    awake = state != 0;
    if (lock) IOLockUnlock(lock);
    return kIOPMAckImplied;
}

IOReturn GXFP5130::newUserClient(task_t owningTask, void *securityID, UInt32 type, IOUserClient **handler) {
    GXFP5130Client *c = OSTypeAlloc(GXFP5130Client);
    if (!c) return kIOReturnNoMemory;
    if (!c->initWithTask(owningTask, securityID, type) || !c->attach(this) || !c->start(this)) {
        c->detach(this);
        c->release();
        return kIOReturnNotPermitted;
    }
    *handler = c;
    return kIOReturnSuccess;
}

// ---------------------------------------------------------------- operazioni

IOReturn GXFP5130::getInfo(uint64_t out[7]) {
    UInt32 irq = 0xFF, wd = 0xFF, rd = 0xFF;
    if (gpioOk && awake) {
        gpioGetIrq(&irq);
        gpioGetWriteDone(&wd);
        gpioGetReadDone(&rd);
    }
    out[0] = phys; out[1] = kMailboxSize; out[2] = irq; out[3] = wd; out[4] = rd;
    out[5] = writesAllowed; out[6] = gpioOk ? 1 : 0;
    return kIOReturnSuccess;
}

IOReturn GXFP5130::readWindow(UInt32 off, UInt32 len, void *dst) {
    if (!mmio || !awake) return kIOReturnNotReady;
    if ((off | len) & 7 || len == 0 || off + len > kMailboxSize) return kIOReturnBadArgument;
    UInt64 *d = static_cast<UInt64 *>(dst);
    for (UInt32 i = 0; i < len / 8; i++)
        d[i] = *reinterpret_cast<volatile UInt64 *>(mmio + off + i * 8);
    OSSynchronizeIO();
    return kIOReturnSuccess;
}

IOReturn GXFP5130::writeFrame(const void *src, UInt32 len) {
    if (!writesAllowed) return kIOReturnNotPermitted;
    if (!mmio || !awake || !gpioOk) return kIOReturnNotReady;
    if (len & 7 || len < 8 || len > kTxMax) return kIOReturnBadArgument;
    const UInt64 *s = static_cast<const UInt64 *>(src);
    for (UInt32 i = 0; i < len / 8; i++)
        *reinterpret_cast<volatile UInt64 *>(mmio + i * 8) = s[i];
    OSSynchronizeIO();
    // Impulso write-done come gxfp_gpio_pulse_write_done(): basso 50 us, alto 4 ms, basso + 200 us
    gpioSetWriteDone(0); IODelay(50);
    gpioSetWriteDone(1); IODelay(4000);
    gpioSetWriteDone(0); IODelay(200);
    return kIOReturnSuccess;
}

IOReturn GXFP5130::setReadDone(UInt32 v) {
    if (!writesAllowed) return kIOReturnNotPermitted;
    if (!awake || !gpioOk) return kIOReturnNotReady;
    IOReturn r = gpioSetReadDone(v);
    if (!v) IODelay(200);
    return r;
}

IOReturn GXFP5130::pulseReadDone() {
    if (!writesAllowed) return kIOReturnNotPermitted;
    if (!awake || !gpioOk) return kIOReturnNotReady;
    gpioSetReadDone(1); IODelay(50);
    gpioSetReadDone(0); IODelay(200);
    return kIOReturnSuccess;
}

IOReturn GXFP5130::waitIrq(UInt32 level, UInt32 timeoutMs, uint64_t *got, uint64_t *elapsedMs) {
    if (!awake || !gpioOk) return kIOReturnNotReady;
    if (timeoutMs > 30000) timeoutMs = 30000;
    UInt32 v = 0xFF;
    for (UInt32 t = 0;; t++) {
        if (gpioGetIrq(&v) != kIOReturnSuccess) return kIOReturnIOError;
        if (v == level || t >= timeoutMs) { *got = v; *elapsedMs = t; break; }
        IOLockUnlock(lock); IOSleep(1); IOLockLock(lock);
        if (!awake) return kIOReturnNotReady;
    }
    return v == level ? kIOReturnSuccess : kIOReturnTimeout;
}

// ---------------------------------------------------------------- user client

bool GXFP5130Client::initWithTask(task_t owningTask, void *securityID, UInt32 type) {
    if (!IOUserClient::initWithTask(owningTask, securityID, type)) return false;
    privileged = clientHasPrivilege(securityID, kIOClientPrivilegeAdministrator) == kIOReturnSuccess;
    return privileged;   // solo root
}

bool GXFP5130Client::start(IOService *provider) {
    dev = OSDynamicCast(GXFP5130, provider);
    return dev && IOUserClient::start(provider);
}

IOReturn GXFP5130Client::clientClose() {
    terminate();
    return kIOReturnSuccess;
}

IOReturn GXFP5130Client::externalMethod(uint32_t sel, IOExternalMethodArguments *a,
                                        IOExternalMethodDispatch *, OSObject *, void *) {
    if (!dev || !dev->lock || !privileged) return kIOReturnNotPermitted;
    IOReturn r = kIOReturnUnsupported;
    IOLockLock(dev->lock);
    switch (sel) {
    case kSelGetInfo:
        if (a->scalarOutputCount < 7) { r = kIOReturnBadArgument; break; }
        r = dev->getInfo(a->scalarOutput);
        a->scalarOutputCount = 7;
        break;
    case kSelReadWindow: {
        if (a->scalarInputCount < 2 || !a->structureOutput) { r = kIOReturnBadArgument; break; }
        UInt32 off = (UInt32)a->scalarInput[0], len = (UInt32)a->scalarInput[1];
        if (len > a->structureOutputSize || len > kMailboxSize) { r = kIOReturnBadArgument; break; }
        r = dev->readWindow(off, len, a->structureOutput);
        if (r == kIOReturnSuccess) a->structureOutputSize = len;
        break;
    }
    case kSelWriteFrame:
        if (!a->structureInput || a->structureInputSize > kTxMax) { r = kIOReturnBadArgument; break; }
        {
            UInt64 buf[kTxMax / 8] = {};
            memcpy(buf, a->structureInput, a->structureInputSize);
            r = dev->writeFrame(buf, a->structureInputSize);
        }
        break;
    case kSelSetReadDone:
        r = a->scalarInputCount < 1 ? kIOReturnBadArgument : dev->setReadDone((UInt32)a->scalarInput[0]);
        break;
    case kSelPulseReadDone:
        r = dev->pulseReadDone();
        break;
    case kSelWaitIrq:
        if (a->scalarInputCount < 2 || a->scalarOutputCount < 2) { r = kIOReturnBadArgument; break; }
        r = dev->waitIrq((UInt32)a->scalarInput[0], (UInt32)a->scalarInput[1], &a->scalarOutput[0], &a->scalarOutput[1]);
        a->scalarOutputCount = 2;
        break;
    }
    IOLockUnlock(dev->lock);
    return r;
}
