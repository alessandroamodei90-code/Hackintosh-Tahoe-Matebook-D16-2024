// SmoothBacklight: fades brightness changes requested by macOS on the Tiger Lake
// framebuffer driver. It replaces only the call made for the 'bklt' attribute;
// hwSetBacklight itself, and WhateverXe's route on it, are left untouched.
// Fade idea: WhateverGreen's backlight smoother (Acidanthera).
#include <Headers/plugin_start.hpp>
#include <Headers/kern_api.hpp>
#include <Headers/kern_util.hpp>
#include <IOKit/IOLib.h>
#include <IOKit/IORegistryEntry.h>
#include <kern/thread_call.h>
#include <kern/clock.h>
#include "ramp.hpp"

// Offsets valid only for the driver build whose bytes are checked below.
static constexpr size_t CallSite = 0x35858, PatchAt = 0x35867, SetBacklight = 0x4A56A, SetBacklightBody = 0x4A578;
static constexpr size_t FieldBrightness = 0xE58, FieldPeriod = 0xE60, FieldPower = 0x4284;
// cmp [fb+0x4284],2; jne; inc counter; mov esi,r14d; call hwSetBacklight; jmp
static const uint8_t siteBytes[] {
	0x41,0x83,0xBC,0x24,0x84,0x42,0x00,0x00,0x02, 0x0F,0x85,0x2D,0x09,0x00,0x00,
	0x48,0xFF,0x05,0xD2,0x56,0x0A,0x00, 0x44,0x89,0xF6, 0xE8,0xF4,0x4C,0x01,0x00, 0xE9,0x19,0x09,0x00,0x00 };
// Body after the part another plugin may have routed.
static const uint8_t bodyBytes[] { 0x41,0x89,0xF6,0x48,0x89,0xFB,0x48,0x8B,0xBF,0xD0,0x00,0x00,0x00 };
static constexpr size_t PatchSize = 15;

typedef uint32_t (*t_set)(void *, uint32_t);
static struct {
	IOLock *lock;
	thread_call_t call;
	t_set set;
	void *controller, *framebuffer;
	Ramp::Fade fade;
	uint32_t current, target; // panel levels
	uint32_t reported; // level macOS asked for and reads back
	uint32_t generation, ramps, streak;
	uint64_t lastRequest, lastTick;
	uint32_t maxGapUs, maxWriteUs, writes; // since the last finished fade
	Ramp::Mode mode;
	bool active;
} sb;

static inline volatile uint32_t &field(void *object, size_t offset) {
	return *reinterpret_cast<volatile uint32_t *>(static_cast<uint8_t *>(object) + offset);
}

static inline uint64_t nowNs() {
	uint64_t ns;
	absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
	return ns;
}

// Writes a level at once; macOS keeps reading back the level it asked for.
static uint32_t setNow(void *controller, uint32_t level) {
	const uint32_t result = sb.set(controller, level);
	IOLockLock(sb.lock);
	field(controller, FieldBrightness) = sb.reported;
	IOLockUnlock(sb.lock);
	return result;
}

// The lock is never held across set(): WhateverXe takes its own locks there.
static void tick(thread_call_param_t, thread_call_param_t) {
	IOLockLock(sb.lock);
	if (!sb.active) { IOLockUnlock(sb.lock); return; }
	void *controller = sb.controller;
	if (field(sb.framebuffer, FieldPower) != 2) {
		// Panel is going down: stop writing, leave the final level for the next power-on.
		field(controller, FieldBrightness) = sb.reported;
		sb.active = false;
		IOLockUnlock(sb.lock);
		return;
	}
	const uint64_t start = nowNs();
	const uint32_t previous = sb.current, generation = sb.generation;
	bool settled = false;
	const uint32_t next = sb.fade.advance(start, sb.target, settled);
	if (sb.lastTick && (start - sb.lastTick) / 1000 > sb.maxGapUs) sb.maxGapUs = uint32_t((start - sb.lastTick) / 1000);
	sb.lastTick = start;
	IOLockUnlock(sb.lock);

	const uint32_t result = next != previous ? sb.set(controller, next) : 0;
	const uint32_t cost = uint32_t((nowNs() - start) / 1000);

	IOLockLock(sb.lock);
	if (generation != sb.generation) {
		// An immediate level was set meanwhile; make sure it is the last one written.
		const bool active = sb.active;
		const uint32_t level = sb.current;
		IOLockUnlock(sb.lock);
		if (!active) setNow(controller, level);
		return;
	}
	field(controller, FieldBrightness) = sb.reported;
	sb.current = next;
	if (next != previous) sb.writes++;
	if (cost > sb.maxWriteUs) sb.maxWriteUs = cost;
	uint32_t done = 0, stats[5] {};
	if (result != 0 || (settled && next == sb.target)) {
		sb.active = false;
		done = ++sb.ramps;
		// longest pause and longest write (us), writes, PWM period, mode
		stats[0] = sb.maxGapUs; stats[1] = sb.maxWriteUs; stats[2] = sb.writes;
		stats[3] = field(controller, FieldPeriod); stats[4] = sb.mode;
	} else {
		uint64_t deadline;
		clock_interval_to_deadline(Ramp::TickMs, kMillisecondScale, &deadline);
		thread_call_enter_delayed(sb.call, deadline);
	}
	IOLockUnlock(sb.lock);
	if (done) {
		IORegistryEntry::getRegistryRoot()->setProperty("SmoothBacklightRamps", done, 32);
		IORegistryEntry::getRegistryRoot()->setProperty("SmoothBacklightStats", stats, sizeof(stats));
	}
}

extern "C" __attribute__((used, visibility("hidden"))) uint32_t smoothBacklightRequest(void *controller, uint32_t level, void *framebuffer) {
	if (level > Ramp::Max) return sb.set(controller, level);
	// Keys and slider never reach black. Turning the panel off does not pass here.
	const uint32_t asked = level < Ramp::Floor ? Ramp::Floor : level;
	level = Ramp::lift(level);
	const uint64_t now = nowNs();
	IOLockLock(sb.lock);
	const uint64_t pause = now - sb.lastRequest;
	if (pause < Ramp::StreamGap) sb.streak++; // same key press or slider drag
	else {
		sb.streak = 1;
		if (pause > Ramp::StreamHold) sb.mode = Ramp::Tap;
		else if (sb.mode == Ramp::Tap) sb.mode = Ramp::Held;
	}
	if (sb.streak >= Ramp::StreamCount) sb.mode = Ramp::Stream;
	sb.lastRequest = now;
	// Unless someone else changed it, the panel still shows our last level.
	if (!sb.active && (!sb.current || field(controller, FieldBrightness) != sb.reported)) sb.current = field(controller, FieldBrightness);
	sb.reported = asked;
	if (Ramp::immediate(sb.current, level)) {
		sb.active = false;
		sb.current = sb.target = level;
		sb.generation++;
		IOLockUnlock(sb.lock);
		return setNow(controller, level);
	}
	sb.controller = controller;
	sb.framebuffer = framebuffer;
	if (!sb.active) {
		if (!sb.current) {
			// From black: light up at the lowest level, then fade.
			sb.fade.begin(Ramp::Floor, now);
		} else sb.fade.begin(sb.current, now);
	}
	if (!sb.active || level != sb.target) sb.fade.retarget(level, now, sb.mode);
	sb.target = level;
	field(controller, FieldBrightness) = asked; // what macOS reads back
	if (!sb.active) {
		sb.active = true;
		sb.lastTick = 0;
		sb.maxGapUs = sb.maxWriteUs = sb.writes = 0;
		thread_call_enter(sb.call);
	}
	IOLockUnlock(sb.lock);
	return 0;
}

// At the patched site r12 holds the framebuffer.
extern "C" void smoothBacklightEntry();
__asm__(".text\n.p2align 4\n.private_extern _smoothBacklightEntry\n_smoothBacklightEntry:\n"
        "\tmovq %r12, %rdx\n\tjmp _smoothBacklightRequest\n");

static void processKext(void *, KernelPatcher &patcher, size_t, mach_vm_address_t address, size_t size) {
	if (sb.set || size < SetBacklightBody + sizeof(bodyBytes)) return;
	if (memcmp(reinterpret_cast<void *>(address + CallSite), siteBytes, sizeof(siteBytes)) ||
	    memcmp(reinterpret_cast<void *>(address + SetBacklightBody), bodyBytes, sizeof(bodyBytes))) return;
	sb.lock = IOLockAlloc();
	sb.call = thread_call_allocate(tick, nullptr);
	if (!sb.lock || !sb.call) { SYSLOG("smbl", "allocation failed, brightness left native"); return; }
	sb.set = reinterpret_cast<t_set>(address + SetBacklight);

	// movabs rax, entry; mov esi, r14d; call rax
	uint8_t patch[PatchSize] { 0x48,0xB8, 0,0,0,0,0,0,0,0, 0x44,0x89,0xF6, 0xFF,0xD0 };
	const auto entry = reinterpret_cast<uint64_t>(smoothBacklightEntry);
	memcpy(patch + 2, &entry, sizeof(entry));
	patcher.clearError();
	patcher.routeBlock(address + PatchAt, patch, sizeof(patch));
	const bool ok = patcher.getError() == KernelPatcher::Error::NoError &&
		!memcmp(reinterpret_cast<void *>(address + PatchAt), patch, sizeof(patch));
	patcher.clearError();
	IORegistryEntry::getRegistryRoot()->setProperty("SmoothBacklightReady", ok);
	SYSLOG("smbl", "brightness fade %s", ok ? "ready" : "not installed");
}

static const char *bootargOff[] { "-smbloff" };
static const char *bootargDebug[] { "-smbldbg" };
static const char *bootargBeta[] { "-smblbeta" };
PluginConfiguration ADDPR(config) {
	xStringify(PRODUCT_NAME), parseModuleVersion(xStringify(MODULE_VERSION)), LiluAPI::AllowNormal,
	bootargOff, arrsize(bootargOff), bootargDebug, arrsize(bootargDebug), bootargBeta, arrsize(bootargBeta),
	KernelVersion::Tahoe, KernelVersion::Tahoe,
	// WhateverXe already asks Lilu to watch the framebuffer driver: only listen here.
	[]() { lilu.onKextLoadForce(nullptr, 0, processKext, nullptr); }
};

extern "C" {
extern kern_return_t _start(kmod_info_t *, void *);
extern kern_return_t _stop(kmod_info_t *, void *);
extern kern_return_t SmoothBacklight_kern_start(kmod_info_t *, void *);
extern kern_return_t SmoothBacklight_kern_stop(kmod_info_t *, void *);
__attribute__((visibility("default"))) KMOD_EXPLICIT_DECL(local.SmoothBacklight, "1.4.0", _start, _stop)
__attribute__((visibility("hidden"))) kmod_start_func_t *_realmain = SmoothBacklight_kern_start;
__attribute__((visibility("hidden"))) kmod_stop_func_t *_antimain = SmoothBacklight_kern_stop;
__attribute__((visibility("hidden"))) int _kext_apple_cc = __APPLE_CC__;
}
