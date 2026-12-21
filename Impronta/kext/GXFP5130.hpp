// GXFP5130.kext — ponte minimale verso il lettore di impronte Goodix GXFP5130
// (Huawei MateBook D16 2024, MCLF-XX). Nessuna logica del sensore nel kernel:
// solo la casella postale eSPI (MMIO) e i tre GPIO di handshake, via ACPI.
#pragma once
#include <IOKit/IOService.h>
#include <IOKit/IOUserClient.h>
#include <IOKit/IOLocks.h>
#include <IOKit/acpi/IOACPIPlatformDevice.h>

// Pad GPIO dal _CRS di \_SB.SPBA (BIOS 1.13). Comandati via SSDT-GXFP (metodi GFxx).
enum : UInt32 {
    kPadIrq       = 0x0902000B,  // GpioInt, ingresso: il sensore ha una risposta
    kPadWriteDone = 0x090C0010,  // GpioIo, uscita: "ho scritto una trama"
    kPadReadDone  = 0x090C000D,  // GpioIo, uscita: "ho letto un blocco"
};

enum : UInt32 {
    kMailboxSize  = 0x1000,
    kRxOffset     = 0x200,
    kRxChunkMax   = 0xE00,
    kTxMax        = 0x208,       // 8 byte di intestazione + 0x200 di payload
};

// Selettori del user client
enum {
    kSelGetInfo = 0,       // out: fisico, lunghezza, irq, writeDone, readDone, scritture permesse, gpio via acpi
    kSelReadWindow,        // in: offset, lunghezza (multipli di 8) -> struct out
    kSelWriteFrame,        // struct in (multiplo di 8, <= kTxMax) + impulso write-done
    kSelSetReadDone,       // in: 0/1
    kSelPulseReadDone,     // impulso 50 us
    kSelWaitIrq,           // in: livello atteso, timeout ms -> out: livello letto, ms trascorsi
    kSelCount
};

class GXFP5130 : public IOService {
    OSDeclareDefaultStructors(GXFP5130)
public:
    bool start(IOService *provider) override;
    void stop(IOService *provider) override;
    IOReturn setPowerState(unsigned long state, IOService *dev) override;
    IOReturn newUserClient(task_t owningTask, void *securityID, UInt32 type, IOUserClient **handler) override;

    // Usate dal user client, sotto lock
    IOReturn getInfo(uint64_t out[7]);
    IOReturn readWindow(UInt32 off, UInt32 len, void *dst);
    IOReturn writeFrame(const void *src, UInt32 len);
    IOReturn setReadDone(UInt32 v);
    IOReturn pulseReadDone();
    IOReturn waitIrq(UInt32 level, UInt32 timeoutMs, uint64_t *got, uint64_t *elapsedMs);
    IOLock  *lock = nullptr;

private:
    IOACPIPlatformDevice *acpi = nullptr;
    IOMemoryMap *map = nullptr;
    volatile UInt8 *mmio = nullptr;
    IOPhysicalAddress phys = 0;
    bool writesAllowed = false;
    bool awake = true;
    bool gpioOk = false;                // metodi GFxx di SSDT-GXFP trovati sotto SPBA

    IOReturn gpioCall(const char *method, UInt32 *val, bool withValue, UInt32 value);
    IOReturn gpioSetWriteDone(UInt32 v);
    IOReturn gpioSetReadDone(UInt32 v);
    IOReturn gpioGetIrq(UInt32 *v);
    IOReturn gpioGetWriteDone(UInt32 *v);
    IOReturn gpioGetReadDone(UInt32 *v);
    void probeGpio();
};

class GXFP5130Client : public IOUserClient {
    OSDeclareDefaultStructors(GXFP5130Client)
public:
    bool initWithTask(task_t owningTask, void *securityID, UInt32 type) override;
    bool start(IOService *provider) override;
    IOReturn clientClose() override;
    IOReturn externalMethod(uint32_t selector, IOExternalMethodArguments *args,
                            IOExternalMethodDispatch *dispatch, OSObject *target, void *ref) override;
private:
    GXFP5130 *dev = nullptr;
    bool privileged = false;
};
