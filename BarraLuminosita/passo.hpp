// CoreBrightness, DSDeviceNew: "movb $1,0x2d(%rbx); movl $-1.0f,0x30(%rbx); movl %r14d,%edi; call".
// With 1 macOS splits every key press into 10 notifications, which arrive shuffled; with 0 it sends just one.
// Cause and fix found by hatsn71 (github.com/hatsn71/hackintosh-radeon-610m, patch 0073, GPL-2.0).
#pragma once
#include <stdint.h>
#include <stddef.h>
namespace Passo {
static constexpr size_t Pagina = 0x1000, Offset = 0xF00, Byte = 3;
static constexpr uint8_t Atteso[] {0xC6,0x43,0x2D,0x01, 0xC7,0x43,0x30,0x00,0x00,0x80,0xBF, 0x44,0x89,0xF7, 0xE8};
static_assert(Offset + sizeof(Atteso) <= Pagina, "crosses a page");
// Address of the byte to change, or nullptr if this is not the right page.
static inline uint8_t *trova(const void *dati, size_t lunghezza) {
	if (!dati) return nullptr;
	auto p = static_cast<const uint8_t *>(dati);
	for (size_t b = Offset; b + sizeof(Atteso) <= lunghezza; b += Pagina) {
		size_t i = 0;
		while (i < sizeof(Atteso) && p[b + i] == Atteso[i]) i++;
		if (i == sizeof(Atteso)) return const_cast<uint8_t *>(p + b + Byte);
	}
	return nullptr;
}
}
