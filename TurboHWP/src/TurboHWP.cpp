//  TurboHWP: full P-core turbo on Alder Lake mobile (CPUID 0x9A, 4.4 GHz parts), AC power only.
//  Derived from the HWP part of IntelHybridCores (Rodrigo Lacerda Rangel Santos; hchyhchyxh's fork). MIT, see LICENSE.
//
//  XCPM writes IA32_HWP_REQUEST in 100 MHz units; hybrid P-cores count about 78.7 MHz per unit, so a request of 44
//  (4.4 GHz) really asks for about 3.4 GHz. After XCPM asks a P-core for exactly 44, the request becomes the highest
//  level the CPU reports (56). Every other request, the E-cores and all power/thermal limits are left alone.
//
//  Boot-arg: -turbooff (nothing is installed).
//  The energy preference stays the one XCPM asked for (0x80): up to 0.1.2 it became 0, and with every core busy the P-cores
//  took the 35 W budget from the E-cores (-13% work).
//  For tests: debug.turbohwp_epp (-1 = XCPM's, default; 0-255), debug.turbohwp_desired (1 = ask for 56, default; 0 = CPU decides).
//  sysctl:   debug.turbohwp (status, read-only), debug.turbohwp_on (any user: 0 = off now, 1 = on; used by the Soglia Batteria app).
#include <Headers/plugin_start.hpp>
#include <Headers/kern_api.hpp>
#include <IOKit/IOService.h>
#include <IOKit/IOLib.h>
#include <kern/thread_call.h>
#include <sys/sysctl.h>

static constexpr uint32_t MsrPmEnable = 0x770, MsrHwpCaps = 0x771, MsrHwpRequest = 0x774, MsrTurboRatio = 0x1AD;
static constexpr uint64_t MaxDesiredMask = 0xFFFF00, EppMask = 0xFF000000, PackageControl = 1ULL << 42;
static constexpr uint32_t StockRatio = 44, NativeLevel = 56, MaxCpus = 64;

static int (*gReadMsr)(uint32_t, uint32_t *, uint32_t *);
static int (*gWriteMsr)(uint32_t, uint64_t);
static int (*gCpuNumber)();
static void (*gRendezvous)(void (*)(void *), void *);
static const volatile int *gXcpmAssertions;
extern "C" { __attribute__((visibility("hidden"))) mach_vm_address_t turboOriginal; }

enum CpuState : uint8_t { Unknown, Eligible, Excluded };
struct PerCpu { uint64_t caps, ratios, original, adjusted; uint32_t writes; uint8_t type, state; };
static PerCpu gCpu[MaxCpus];
static const char *gStatus = "not started";
static bool gActive;
static int gWanted = 1;
static int gEpp = -1, gDesired = 1;
static bool gReload;
static IOService *gPower;
static IONotifier *gNotifier;
static thread_call_t gTick;

static bool readMsr(uint32_t msr, uint64_t &v) {
	uint32_t lo = 0, hi = 0;
	if (gReadMsr(msr, &lo, &hi)) return false;
	v = (static_cast<uint64_t>(hi) << 32) | lo;
	return true;
}

static void cpuid(uint32_t leaf, uint32_t &a, uint32_t &b, uint32_t &c, uint32_t &d) {
	asm volatile("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(leaf), "c"(0));
}

// Once per CPU, interrupts off. Anything unexpected excludes the CPU for good.
static void probeCpu(PerCpu &cpu) {
	uint32_t a, b, c, d;
	uint64_t enabled = 0;
	cpu.state = Excluded;
	cpuid(0x1A, a, b, c, d);
	cpu.type = a >> 24;
	if (cpu.type != 0x40) return;
	if (!readMsr(MsrPmEnable, enabled) || !(enabled & 1)) return;
	if (!readMsr(MsrHwpCaps, cpu.caps) || (cpu.caps & 0xFF) != NativeLevel) return;
	if (!readMsr(MsrTurboRatio, cpu.ratios) || (cpu.ratios & 0xFF) != StockRatio) return;
	cpu.state = Eligible;
}

extern "C" __attribute__((used, noinline, visibility("hidden"))) void turboApply() {
	if (!__atomic_load_n(&gActive, __ATOMIC_ACQUIRE) || *gXcpmAssertions) return;
	uint64_t flags;
	asm volatile("pushfq\n\tpopq %0\n\tcli" : "=r"(flags) :: "memory", "cc");
	const int n = gCpuNumber();
	if (__atomic_load_n(&gActive, __ATOMIC_ACQUIRE) && n >= 0 && n < static_cast<int>(MaxCpus)) {
		auto &cpu = gCpu[n];
		if (cpu.state == Unknown) probeCpu(cpu);
		uint64_t now = 0;
		if (cpu.state == Eligible && readMsr(MsrHwpRequest, now) &&
		    (now & MaxDesiredMask) == ((StockRatio << 16) | (StockRatio << 8))) {
			const int epp = __atomic_load_n(&gEpp, __ATOMIC_RELAXED);
			const uint64_t preference = epp < 0 ? now & EppMask : static_cast<uint64_t>(epp & 0xFF) << 24;
			const uint64_t desired = __atomic_load_n(&gDesired, __ATOMIC_RELAXED) ? NativeLevel << 16 : 0;
			const uint64_t full = (now & ~(MaxDesiredMask | EppMask | PackageControl)) | preference | desired | (NativeLevel << 8);
			if (gWriteMsr(MsrHwpRequest, full) == 0) { cpu.original = now; cpu.adjusted = full; cpu.writes++; }
			else cpu.state = Excluded;
		}
	}
	if (flags & 0x200) asm volatile("sti" ::: "memory", "cc");
}

// XCPM's writer has compiler-chosen register assumptions: keep registers and flags as it left them.
__attribute__((naked)) static void turboHook() {
	asm volatile(
		"leaq -8(%rsp), %rsp\n\tcallq *_turboOriginal(%rip)\n\tleaq 8(%rsp), %rsp\n\t"
		"pushfq\n\tpushq %rax\n\tpushq %rcx\n\tpushq %rdx\n\tpushq %rsi\n\tpushq %rdi\n\t"
		"pushq %r8\n\tpushq %r9\n\tpushq %r10\n\tpushq %r11\n\t"
		"leaq -8(%rsp), %rsp\n\tcallq _turboApply\n\tleaq 8(%rsp), %rsp\n\t"
		"popq %r11\n\tpopq %r10\n\tpopq %r9\n\tpopq %r8\n\tpopq %rdi\n\tpopq %rsi\n\t"
		"popq %rdx\n\tpopq %rcx\n\tpopq %rax\n\tpopfq\n\tretq\n\t");
}

// Runs on every CPU with interrupts off: puts back XCPM's own request where ours is still in place.
static void restoreCpu(void *) {
	const int n = gCpuNumber();
	if (n < 0 || n >= static_cast<int>(MaxCpus)) return;
	auto &cpu = gCpu[n];
	uint64_t now = 0;
	if (cpu.adjusted && readMsr(MsrHwpRequest, now) && now == cpu.adjusted) gWriteMsr(MsrHwpRequest, cpu.original);
	cpu.adjusted = 0;
}

static bool onAC() {
	auto connected = gPower ? OSDynamicCast(OSBoolean, gPower->getProperty("ExternalConnected")) : nullptr;
	return connected && connected->isTrue();
}

static void tick(thread_call_param_t, thread_call_param_t) {
	const bool want = __atomic_load_n(&gWanted, __ATOMIC_RELAXED) && onAC();
	const bool was = __atomic_exchange_n(&gActive, want, __ATOMIC_ACQ_REL);
	// After a change of the test settings too: XCPM's next request is then adjusted with the new values.
	const bool reload = __atomic_exchange_n(&gReload, false, __ATOMIC_ACQ_REL);
	if (was && (!want || reload)) gRendezvous(restoreCpu, nullptr);
	gStatus = want ? "active (AC)" : gWanted ? "waiting for AC" : "turned off";
	uint64_t next;
	clock_interval_to_deadline(5, kSecondScale, &next);
	thread_call_enter_delayed(gTick, next);
}

static bool powerPublished(void *, void *, IOService *service, IONotifier *) {
	// Published once, possibly before ExternalConnected exists: keep it, tick() polls the property.
	if (gPower) return true;
	service->retain();
	gPower = service;
	thread_call_enter(gTick);
	return true;
}

static int statusSysctl SYSCTL_HANDLER_ARGS {
	constexpr size_t Size = 4096;
	auto text = static_cast<char *>(IOMalloc(Size));
	if (!text) return ENOMEM;
	snprintf(text, Size, "%s\n", gStatus);
	size_t used = strlen(text);
	for (uint32_t i = 0; i < MaxCpus && used < Size - 160; i++) {
		const auto &c = gCpu[i];
		if (c.state == Unknown) continue;
		snprintf(text + used, Size - used, "cpu%u type=%x %s caps=%llx ratios=%llx orig=%llx new=%llx writes=%u\n", i,
			c.type, c.state == Eligible ? "ok" : "excluded", c.caps, c.ratios, c.original, c.adjusted, c.writes);
		used = strlen(text);
	}
	const int error = SYSCTL_OUT(req, text, strlen(text) + 1);
	IOFree(text, Size);
	return error;
}
SYSCTL_PROC(_debug, OID_AUTO, turbohwp, CTLTYPE_STRING | CTLFLAG_RD | CTLFLAG_LOCKED, nullptr, 0, statusSysctl, "A", "TurboHWP status");

static int wantedSysctl SYSCTL_HANDLER_ARGS {
	int value = gWanted;
	const int error = sysctl_handle_int(oidp, &value, 0, req);
	if (error || !req->newptr) return error;
	__atomic_store_n(&gWanted, value ? 1 : 0, __ATOMIC_RELAXED);
	if (gTick && gPower) thread_call_enter(gTick);
	return 0;
}
SYSCTL_PROC(_debug, OID_AUTO, turbohwp_on, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_ANYBODY | CTLFLAG_LOCKED, nullptr, 0, wantedSysctl, "I", "TurboHWP on/off");

static int settingSysctl SYSCTL_HANDLER_ARGS {
	auto setting = static_cast<int *>(arg1);
	int value = *setting;
	const int error = sysctl_handle_int(oidp, &value, 0, req);
	if (error || !req->newptr) return error;
	if (setting == &gEpp ? value < -1 || value > 255 : value < 0 || value > 1) return EINVAL;
	__atomic_store_n(setting, value, __ATOMIC_RELAXED);
	__atomic_store_n(&gReload, true, __ATOMIC_RELEASE);
	if (gTick && gPower) thread_call_enter(gTick);
	return 0;
}
SYSCTL_PROC(_debug, OID_AUTO, turbohwp_epp, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_ANYBODY | CTLFLAG_LOCKED, &gEpp, 0, settingSysctl, "I", "TurboHWP energy preference");
SYSCTL_PROC(_debug, OID_AUTO, turbohwp_desired, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_ANYBODY | CTLFLAG_LOCKED, &gDesired, 0, settingSysctl, "I", "TurboHWP desired level");

template <typename T> static bool solve(KernelPatcher &p, const char *name, T &out) {
	out = reinterpret_cast<T>(p.solveSymbol(KernelPatcher::KernelID, name));
	p.clearError();
	return out != nullptr;
}

static const char *install(KernelPatcher &patcher) {
	uint32_t a, b, c, d;
	cpuid(0, a, b, c, d);
	if (a < 0x1A || b != 0x756E6547) return "unsupported CPU";   // "Genu"
	cpuid(1, a, b, c, d);
	if (((a >> 8) & 0xF) != 6 || (((a >> 4) & 0xF) | ((a >> 12) & 0xF0)) != 0x9A) return "unsupported CPU model";
	cpuid(7, a, b, c, d);
	if (!(d & (1U << 15))) return "not a hybrid CPU";

	const uint8_t *base = nullptr;
	if (!solve(patcher, "_rdmsr_carefully", gReadMsr) || !solve(patcher, "_wrmsr_carefully", gWriteMsr) ||
	    !solve(patcher, "_cpu_number", gCpuNumber) || !solve(patcher, "_mp_rendezvous_no_intrs", gRendezvous) ||
	    !solve(patcher, "_xcpm_assert_enable", gXcpmAssertions) || !solve(patcher, "_xcpm_enable_pstate_ctrs", base))
		return "kernel symbols not found";

	// xnu-12377.161 (Darwin 25.6.0): XCPM's HWP request writer and two of its callers, byte for byte.
	static const uint8_t call1[] {0xe8, 0xfb, 0x0a, 0x00, 0x00}, call2[] {0xe8, 0xca, 0x03, 0x00, 0x00};
	static const uint8_t prologue[] {0x55, 0x48, 0x89, 0xe5, 0x53, 0x50, 0x89, 0xfb, 0x83, 0x3d};
	static const uint8_t branch[] {0x00, 0x0f, 0x85, 0xfc, 0x01, 0x00, 0x00};
	static const uint8_t write1[] {0x89, 0xf8, 0xc1, 0xea, 0x18, 0xb9, 0x74, 0x07, 0x00, 0x00, 0x0f, 0x30};
	static const uint8_t write2[] {0xb9, 0x74, 0x07, 0x00, 0x00, 0x49, 0x89, 0xd0, 0x48, 0x89, 0xf2, 0x0f, 0x30, 0x4c, 0x89, 0xc2};
	const uint8_t *writer = base + 0x1190;
	int32_t assertOffset;
	memcpy(&assertOffset, writer + sizeof(prologue), sizeof(assertOffset));
	if (memcmp(base + 0x690, call1, sizeof(call1)) || memcmp(base + 0xdc1, call2, sizeof(call2)) ||
	    memcmp(writer, prologue, sizeof(prologue)) || memcmp(writer + 14, branch, sizeof(branch)) ||
	    memcmp(writer + 0x168, write1, sizeof(write1)) || memcmp(writer + 0x1b3, write2, sizeof(write2)) ||
	    writer + 15 + assertOffset != reinterpret_cast<const uint8_t *>(const_cast<const int *>(gXcpmAssertions)))
		return "kernel code differs, not installed";

	// Only a 5-byte jump keeps Lilu from copying the RIP-relative compare that follows the prologue.
	const auto from = reinterpret_cast<mach_vm_address_t>(writer);
	const int64_t jump = static_cast<int64_t>(reinterpret_cast<mach_vm_address_t>(turboHook) - (from + 5));
	if (jump != static_cast<int32_t>(jump)) return "hook out of range";

	gTick = thread_call_allocate_with_options(tick, nullptr, THREAD_CALL_PRIORITY_KERNEL, THREAD_CALL_OPTIONS_ONCE);
	if (!gTick) return "no timer";
	KernelPatcher::RouteRequest route(nullptr, turboHook, turboOriginal);
	route.from = from;
	const bool routed = patcher.routeMultiple(KernelPatcher::KernelID, &route, 1) && turboOriginal;
	patcher.clearError();
	if (!routed) return "route failed";
	return nullptr;
}

static void start(KernelPatcher &patcher) {
	sysctl_register_oid(&sysctl__debug_turbohwp);
	if (const char *error = install(patcher)) { gStatus = error; SYSLOG("turbo", "%s", error); return; }
	gStatus = "installed, no battery service yet";
	sysctl_register_oid(&sysctl__debug_turbohwp_on);
	sysctl_register_oid(&sysctl__debug_turbohwp_epp);
	sysctl_register_oid(&sysctl__debug_turbohwp_desired);
	if (auto match = IOService::serviceMatching("IOPMPowerSource")) {
		gNotifier = IOService::addMatchingNotification(gIOPublishNotification, match, powerPublished, nullptr);
		match->release();
	}
}

static const char *bootargOff[] {"-turbooff"};
static const char *bootargDebug[] {"-turbodbg"};
PluginConfiguration ADDPR(config) {
	xStringify(PRODUCT_NAME),
	parseModuleVersion(xStringify(MODULE_VERSION)),
	LiluAPI::AllowNormal,
	bootargOff, arrsize(bootargOff),
	bootargDebug, arrsize(bootargDebug),
	nullptr, 0,
	KernelVersion::Tahoe,
	KernelVersion::Tahoe,
	[]() { lilu.onPatcherLoadForce([](void *, KernelPatcher &patcher) { start(patcher); }); },
};
