// BarraLuminosita ("brightness bar"): one notification per brightness key press, so the bar stops in the right place.
// Changes one byte of CoreBrightness in memory when macOS loads that page. No file is modified.
// SPDX-License-Identifier: GPL-2.0-only (idea and bytes: hatsn71, see passo.hpp)
#include <Headers/plugin_start.hpp>
#include <Headers/kern_api.hpp>
#include <Headers/kern_util.hpp>
#include <IOKit/IOLib.h>
#include <IOKit/IORegistryEntry.h>
#include <kern/thread_call.h>
#include <libkern/OSAtomic.h>
#include "passo.hpp"

static mach_vm_address_t orgPage, orgRange;
static thread_call_t pubblica;
static volatile SInt32 cambiate;

// The registry is updated separately: waiting is not allowed while a page is being loaded.
static void aggiornaRegistro(thread_call_param_t, thread_call_param_t) {
	IORegistryEntry::getRegistryRoot()->setProperty("BarraLuminositaPagine", uint32_t(cambiate), 32);
}

static void controlla(const void *dati, size_t lunghezza) {
	uint8_t *b = Passo::trova(dati, lunghezza);
	if (!b) return;
	static const uint8_t uno[] {1}, zero[] {0};
	if (KernelPatcher::findAndReplace(b, 1, uno, zero)) {
		OSIncrementAtomic(&cambiate);
		thread_call_enter(pubblica);
	}
}

static void wrapPage(vnode *vp, memory_object_t pager, memory_object_offset_t off, const void *dati, int *valid, int *tainted, int *nx) {
	FunctionCast(wrapPage, orgPage)(vp, pager, off, dati, valid, tainted, nx);
	controlla(dati, Passo::Pagina);
}

static boolean_t wrapRange(vnode *vp, memory_object_t pager, memory_object_offset_t off, const void *dati, vm_size_t len, unsigned *esito) {
	const boolean_t r = FunctionCast(wrapRange, orgRange)(vp, pager, off, dati, len, esito);
	controlla(dati, len);
	return r;
}

static void avvio(void *, KernelPatcher &patcher) {
	pubblica = thread_call_allocate(aggiornaRegistro, nullptr);
	if (!pubblica) return;
	KernelPatcher::RouteRequest r[] {
		{"_cs_validate_page", wrapPage, orgPage},
		{"_cs_validate_range", wrapRange, orgRange},
	};
	const bool ok = patcher.routeMultipleLong(KernelPatcher::KernelID, r, arrsize(r));
	patcher.clearError();
	SYSLOG("barra", "aggancio %s", ok ? "pronto" : "non riuscito");
	IORegistryEntry::getRegistryRoot()->setProperty("BarraLuminositaPronta", ok);
}

static const char *bootargOff[] {"-barraoff"};
static const char *bootargDebug[] {"-barradbg"};
static const char *bootargBeta[] {"-barrabeta"};
PluginConfiguration ADDPR(config) {
	xStringify(PRODUCT_NAME), parseModuleVersion(xStringify(MODULE_VERSION)), LiluAPI::AllowNormal,
	bootargOff, arrsize(bootargOff), bootargDebug, arrsize(bootargDebug), bootargBeta, arrsize(bootargBeta),
	KernelVersion::Tahoe, KernelVersion::Tahoe,
	[]() { lilu.onPatcherLoadForce(avvio); }
};
extern "C" {
extern kern_return_t _start(kmod_info_t *, void *);
extern kern_return_t _stop(kmod_info_t *, void *);
extern kern_return_t BarraLuminosita_kern_start(kmod_info_t *, void *);
extern kern_return_t BarraLuminosita_kern_stop(kmod_info_t *, void *);
__attribute__((visibility("default"))) KMOD_EXPLICIT_DECL(local.BarraLuminosita, "1.0.0", _start, _stop)
__attribute__((visibility("hidden"))) kmod_start_func_t *_realmain = BarraLuminosita_kern_start;
__attribute__((visibility("hidden"))) kmod_stop_func_t *_antimain = BarraLuminosita_kern_stop;
__attribute__((visibility("hidden"))) int _kext_apple_cc = __APPLE_CC__;
}
