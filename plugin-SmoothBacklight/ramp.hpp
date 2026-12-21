// Pure ramp logic, shared by the kext and the userspace test.
#pragma once
#include <stdint.h>
namespace Ramp {
// macOS sends linear light levels on a steep curve: one key step is ~25% more
// or less light at any level. Moving on the logarithm keeps the fade even.
static constexpr uint32_t Max = 65535;
static constexpr uint32_t Floor = 655;           // lowest lit level macOS uses (1%)
static constexpr uint32_t TickMs = 5;            // one PWM period at 200 Hz
static constexpr uint64_t Ms = 1000000;
static constexpr uint64_t HeldTime = 250 * Ms;   // a held key repeats every ~267 ms: no pause between steps
static constexpr uint64_t TapTime = 120 * Ms;    // single tap: stay close to the bar, which moves in ~50 ms
static constexpr uint64_t StreamGap = 60 * Ms;   // requests closer than this...
static constexpr uint32_t StreamCount = 6;       // ...this many in a row are a slider (a key sends up to 4)
static constexpr uint64_t StreamHold = 400 * Ms; // longest pause inside one slider drag or one held key
static constexpr int64_t HeldSpring = 20, TapSpring = 30, StreamSpring = 60; // 1/s
enum Mode : uint32_t { Tap, Held, Stream };
static constexpr uint32_t LiftTop = 6554, LiftBy = 200;

// Level sent to the panel. macOS uses 1% both for the first notch and just above
// black; with black raised to 1% the first notch must be a bit brighter.
static inline uint32_t lift(uint32_t level) {
	if (level < Floor) return Floor;
	return level < LiftTop ? level + LiftBy * (LiftTop - level) / LiftTop : level;
}

// log2 in Q16, x >= 1
static inline uint32_t log2q(uint32_t x) {
	uint32_t i = 31 - __builtin_clz(x), r = i << 16;
	uint64_t y = uint64_t(x) << (31 - i);
	for (int b = 15; b >= 0; b--) {
		y = (y * y) >> 31;
		if (y >> 32) { y >>= 1; r |= 1U << b; }
	}
	return r;
}
static inline uint32_t exp2q(uint32_t v) {
	static const uint32_t root[16] { 1518500250U,1276901417U,1170923762U,1121280436U,1097253708U,1085434106U,1079572136U,1076653033U,1075196443U,1074468888U,1074105294U,1073923544U,1073832680U,1073787251U,1073764537U,1073753181U };
	uint64_t y = 1ULL << 30;
	for (int k = 0; k < 16; k++) if (v & (0x8000U >> k)) y = (y * root[k]) >> 30;
	const uint32_t i = v >> 16;
	return uint32_t(((y << i) + (1ULL << 29)) >> 30);
}
// A goal glides to the target, a critically damped spring follows the goal. A new
// target never resets position or speed, so irregular key repeats do not jerk.
struct Fade {
	int64_t from, to;     // glide ends, log2 Q16 << 16
	int64_t pos, speed;   // spring state, speed per second
	uint64_t started, updated;
	Mode mode;

	static int64_t scale(uint32_t level) { return int64_t(log2q(level)) << 16; }
	int64_t goal(uint64_t now) const {
		const uint64_t t = now > started ? now - started : 0;
		const uint64_t time = mode == Held ? HeldTime : TapTime;
		if (mode == Stream || t >= time) return to;
		return from + (to - from) / int64_t(time / 1000) * int64_t(t / 1000);
	}
	void begin(uint32_t level, uint64_t now) {
		from = to = pos = scale(level);
		speed = 0;
		started = updated = now;
		mode = Tap;
	}
	void retarget(uint32_t level, uint64_t now, Mode next) {
		from = goal(now);
		to = scale(level);
		started = now;
		mode = next;
	}
	// Advances to now and returns the level; settled once it can stop.
	uint32_t advance(uint64_t now, uint32_t target, bool &settled) {
		static constexpr uint64_t Step = Ms / 4;
		static constexpr int64_t PerSecond = 4000, Top = (16LL << 32) - (1LL << 18);
		if (now > updated + 200 * Ms) updated = now - 200 * Ms;
		const int64_t w = mode == Stream ? StreamSpring : mode == Held ? HeldSpring : TapSpring;
		while (updated + Step <= now) {
			updated += Step;
			speed += ((goal(updated) - pos) * w * w - 2 * w * speed) / PerSecond;
			pos += speed / PerSecond;
			if (pos < 0) { pos = 0; speed = 0; }
			if (pos > Top) { pos = Top; speed = 0; }
		}
		const int64_t left = to - pos, close = 1LL << 23; // 0.14% of the light
		settled = goal(now) == to && left < close && left > -close && speed < 8 * close && speed > -8 * close;
		if (settled) return target;
		const uint32_t v = exp2q(uint32_t(pos >> 16));
		return v < 1 ? 1 : v > Max ? Max : v;
	}
};
// To black: at once, so nothing is pending when the panel goes down.
static inline bool immediate(uint32_t cur, uint32_t target) {
	return target == 0 || cur > Max || cur == target || (cur == 0 && target <= Floor);
}
}
