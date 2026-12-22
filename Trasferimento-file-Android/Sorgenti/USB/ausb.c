#include "ausb.h"
#include <stdlib.h>
#include <string.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <dispatch/dispatch.h>

typedef IOUSBInterfaceInterface700 IfaceVT;

struct ausb_handle {
    IfaceVT **iface;
    uint8_t in, out;
    uint16_t maxIn, maxOut;
    uint8_t number;
};

// ---- Lettura del registro ----

static bool num(io_registry_entry_t e, CFStringRef key, int *out) {
    CFTypeRef v = IORegistryEntryCreateCFProperty(e, key, kCFAllocatorDefault, 0);
    if (!v) return false;
    bool ok = CFGetTypeID(v) == CFNumberGetTypeID() && CFNumberGetValue(v, kCFNumberIntType, out);
    CFRelease(v);
    return ok;
}

static void str(io_registry_entry_t e, CFStringRef key, char *out, size_t len) {
    out[0] = 0;
    CFTypeRef v = IORegistryEntryCreateCFProperty(e, key, kCFAllocatorDefault, 0);
    if (!v) return;
    if (CFGetTypeID(v) == CFStringGetTypeID() && !CFStringGetCString(v, out, len, kCFStringEncodingUTF8))
        out[0] = 0;
    CFRelease(v);
}

static bool knownPhoneVendor(int vid) {
    static const uint16_t ids[] = {
        0x18d1 /*Google*/, 0x04e8 /*Samsung*/, 0x2717 /*Xiaomi*/, 0x12d1 /*Huawei*/, 0x339b /*Honor*/,
        0x22b8 /*Motorola*/, 0x2a70 /*OnePlus*/, 0x22d9 /*Oppo, Realme*/, 0x2d95 /*Vivo*/, 0x0fce /*Sony*/,
        0x1004 /*LG*/, 0x0bb4 /*HTC*/, 0x0b05 /*Asus*/, 0x2e04 /*Nokia*/, 0x17ef /*Lenovo*/, 0x19d2 /*ZTE*/,
        0x0e8d /*MediaTek*/, 0x2ae5 /*Fairphone*/, 0x1bbb /*TCL, Alcatel*/, 0x05c6 /*Qualcomm*/,
        0x2a45 /*Meizu*/, 0x1782 /*Unisoc*/,
    };
    for (size_t i = 0; i < sizeof ids / sizeof *ids; i++) if (ids[i] == vid) return true;
    return false;
}

static bool isMTP(io_service_t iface, int vid) {
    int c = -1, s = -1, p = -1;
    num(iface, CFSTR("bInterfaceClass"), &c);
    num(iface, CFSTR("bInterfaceSubClass"), &s);
    num(iface, CFSTR("bInterfaceProtocol"), &p);
    if (c == 6 && s == 1 && p == 1) return true;
    if (c != 0xff) return false;
    char name[128];
    str(iface, CFSTR("kUSBString"), name, sizeof name);
    if (!name[0]) str(iface, CFSTR("USB Interface Name"), name, sizeof name);
    if (strstr(name, "MTP")) return true;
    return s == 0xff && p == 0 && !name[0] && knownPhoneVendor(vid);
}

int ausb_scan(ausb_device *out, int max) {
    int n = 0;
    for (int pass = 0; pass < 2; pass++) {
        io_iterator_t it = 0;
        if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it)) return n;
        io_service_t dev;
        while ((dev = IOIteratorNext(it))) {
            ausb_device d;
            memset(&d, 0, sizeof d);
            int vid = 0, pid = 0;
            num(dev, CFSTR("idVendor"), &vid);
            num(dev, CFSTR("idProduct"), &pid);
            d.vendor = (uint16_t)vid;
            d.product = (uint16_t)pid;
            IORegistryEntryGetRegistryEntryID(dev, &d.deviceID);

            bool accessory = false;   // hub, tastiere, chiavette, webcam, Bluetooth...
            if (vid != 0x05ac) {      // i dispositivi Apple non sono telefoni Android
                io_iterator_t kids = 0;
                // Solo i figli diretti: dentro un hub ci sono le interfacce di altri dispositivi.
                if (!IORegistryEntryGetChildIterator(dev, kIOServicePlane, &kids)) {
                    io_service_t k;
                    while ((k = IOIteratorNext(kids))) {
                        if (IOObjectConformsTo(k, "IOUSBHostInterface")) {
                            int c = 0;
                            num(k, CFSTR("bInterfaceClass"), &c);
                            if (c == 1 || c == 3 || c == 8 || c == 9 || c == 14 || c == 0xe0) accessory = true;
                            if (!d.interfaceID && isMTP(k, vid)) {
                                IORegistryEntryGetRegistryEntryID(k, &d.interfaceID);
                                str(k, CFSTR("UsbExclusiveOwner"), d.owner, sizeof d.owner);
                            }
                        }
                        IOObjectRelease(k);
                    }
                    IOObjectRelease(kids);
                }
                int devClass = 0;
                num(dev, CFSTR("bDeviceClass"), &devClass);
                if (devClass == 9 || devClass == 0xe0) accessory = true;
            }
            bool take = pass == 0 ? d.interfaceID != 0
                                  : d.interfaceID == 0 && !accessory && knownPhoneVendor(vid);
            if (take && vid != 0x05ac && n < max) {
                str(dev, CFSTR("USB Vendor Name"), d.vendorName, sizeof d.vendorName);
                str(dev, CFSTR("USB Product Name"), d.productName, sizeof d.productName);
                str(dev, CFSTR("USB Serial Number"), d.serial, sizeof d.serial);
                out[n++] = d;
            }
            IOObjectRelease(dev);
        }
        IOObjectRelease(it);
    }
    return n;
}

// ---- Apertura e scambio dati ----

int ausb_open(uint64_t interfaceID, ausb_handle **out) {
    *out = NULL;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(interfaceID));
    if (!svc) return kIOReturnNoDevice;

    IOCFPlugInInterface **plug = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(svc, kIOUSBInterfaceUserClientTypeID,
                                                         kIOCFPlugInInterfaceID, &plug, &score);
    IOObjectRelease(svc);
    if (kr || !plug) return kr ? kr : kIOReturnNoResources;

    IfaceVT **iface = NULL;
    HRESULT hr = (*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID700), (LPVOID *)&iface);
    IODestroyPlugInInterface(plug);
    if (hr || !iface) return kIOReturnUnsupported;

    kr = (*iface)->USBInterfaceOpen(iface);
    // "Seize" chiede in modo educato a chi lo sta usando di lasciarlo: non forza nulla.
    if (kr == kIOReturnExclusiveAccess) kr = (*iface)->USBInterfaceOpenSeize(iface);
    if (kr) { (*iface)->Release(iface); return kr; }

    ausb_handle *h = calloc(1, sizeof *h);
    h->iface = iface;
    (*iface)->GetInterfaceNumber(iface, &h->number);
    UInt8 count = 0;
    (*iface)->GetNumEndpoints(iface, &count);
    for (UInt8 i = 1; i <= count; i++) {
        UInt8 dir, n, type, interval;
        UInt16 mps;
        if ((*iface)->GetPipeProperties(iface, i, &dir, &n, &type, &mps, &interval)) continue;
        if (type != kUSBBulk) continue;
        if (dir == kUSBIn && !h->in) { h->in = i; h->maxIn = mps; }
        if (dir == kUSBOut && !h->out) { h->out = i; h->maxOut = mps; }
    }
    if (!h->in || !h->out || !h->maxIn || !h->maxOut) { ausb_close(h); return kIOReturnUnsupported; }
    *out = h;
    return 0;
}

void ausb_close(ausb_handle *h) {
    if (!h) return;
    (*h->iface)->USBInterfaceClose(h->iface);
    (*h->iface)->Release(h->iface);
    free(h);
}

int ausb_max_packet(ausb_handle *h) { return h->maxIn; }

int ausb_read(ausb_handle *h, void *buf, uint32_t len, uint32_t timeout_ms, uint32_t *actual) {
    UInt32 size = len;
    // Il primo limite riguarda l'assenza di dati: un trasferimento lento ma vivo non viene interrotto.
    IOReturn r = (*h->iface)->ReadPipeTO(h->iface, h->in, buf, &size, timeout_ms, timeout_ms * 4);
    *actual = r ? 0 : size;
    return r;
}

int ausb_write(ausb_handle *h, const void *buf, uint32_t len, uint32_t timeout_ms) {
    static uint8_t empty;
    return (*h->iface)->WritePipeTO(h->iface, h->out, len ? (void *)buf : &empty, len, timeout_ms, timeout_ms * 4);
}

int ausb_control(ausb_handle *h, uint8_t type, uint8_t request, void *buf, uint16_t len, uint16_t *actual) {
    IOUSBDevRequestTO r = {
        .bmRequestType = type, .bRequest = request, .wValue = 0, .wIndex = h->number,
        .wLength = len, .pData = buf, .noDataTimeout = 2000, .completionTimeout = 2000,
    };
    IOReturn e = (*h->iface)->ControlRequestTO(h->iface, 0, &r);
    if (actual) *actual = e ? 0 : (uint16_t)r.wLenDone;
    return e;
}

void ausb_clear_halts(ausb_handle *h) {
    (*h->iface)->ClearPipeStallBothEnds(h->iface, h->in);
    (*h->iface)->ClearPipeStallBothEnds(h->iface, h->out);
}

int ausb_replug(uint64_t deviceID) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(deviceID));
    if (!svc) return kIOReturnNoDevice;
    IOCFPlugInInterface **plug = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(svc, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plug, &score);
    IOObjectRelease(svc);
    if (kr || !plug) return kr ? kr : kIOReturnNoResources;
    IOUSBDeviceInterface500 **dev = NULL;
    HRESULT hr = (*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID500), (LPVOID *)&dev);
    IODestroyPlugInInterface(plug);
    if (hr || !dev) return kIOReturnUnsupported;
    kr = (*dev)->USBDeviceOpen(dev);
    if (!kr) {
        kr = (*dev)->USBDeviceReEnumerate(dev, 0);
        (*dev)->USBDeviceClose(dev);
    }
    (*dev)->Release(dev);
    return kr;
}

bool ausb_is_timeout(int e) { return e == (int)kIOUSBTransactionTimeout || e == (int)kIOReturnTimeout; }
bool ausb_is_gone(int e) {
    return e == (int)kIOReturnNoDevice || e == (int)kIOReturnNotAttached || e == (int)kIOReturnNotResponding
        || e == (int)kIOReturnNotOpen || e == (int)kIOReturnOffline || e == (int)MACH_SEND_INVALID_DEST;
}
bool ausb_is_busy(int e) { return e == (int)kIOReturnExclusiveAccess || e == (int)kIOReturnBusy; }

// ---- Avvisi di collegamento ----

static void (*watchCB)(void);

static void drained(void *ctx, io_iterator_t it) {
    io_object_t o;
    while ((o = IOIteratorNext(it))) IOObjectRelease(o);
    if (watchCB) watchCB();
}

void ausb_watch(void (*cb)(void)) {
    static IONotificationPortRef port;
    if (port) return;
    port = IONotificationPortCreate(kIOMainPortDefault);
    IONotificationPortSetDispatchQueue(port, dispatch_get_main_queue());
    const char *classes[] = { "IOUSBHostDevice", "IOUSBHostInterface" };
    for (int i = 0; i < 2; i++) {
        io_iterator_t a, b;
        if (!IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching(classes[i]), drained, NULL, &a)) drained(NULL, a);
        if (!IOServiceAddMatchingNotification(port, kIOTerminatedNotification, IOServiceMatching(classes[i]), drained, NULL, &b)) drained(NULL, b);
    }
    watchCB = cb;
}
