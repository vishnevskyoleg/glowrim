#pragma once
#include <cmath>
#include <cstdint>
#include <span>

namespace scene {
struct Rect { int x, y, w, h; };
struct Bulb {
    int x, y, dx, dy, family;
    Rect ember, core;
};
struct Piece {
    int resource, left, width, height, glowPad, shadowPad;
    std::span<const Bulb> bulbs;
};

struct Pixel { std::uint8_t b, g, r, a; };
static_assert(sizeof(Pixel) == 4);

constexpr std::uint8_t multiply(unsigned c, unsigned a) {
    return static_cast<std::uint8_t>((c * a + 127) / 255);
}

enum class Layer { Base, Atlas, Glow, Contact, Wide };

// WIC expands the palette to straight BGRA. The light and glow palettes
// already store premultiplied colors. Only the branch needs multiplication.
constexpr Pixel decode(Pixel p, Layer layer) {
    switch (layer) {
    case Layer::Base:
        return {multiply(p.b,p.a), multiply(p.g,p.a), multiply(p.r,p.a), p.a};
    case Layer::Contact: return {0,0,0,p.r};
    case Layer::Wide: return {0,0,0,p.g};
    default: return p;
    }
}

constexpr unsigned fps = 15;
constexpr float scale = 0.4f;
constexpr int width = 512, height = 224;

// Seconds from a monotonic clock, independent of missed timer messages.
inline float light(bool animate, double seconds, int family) {
    if (!animate) return 1.f;
    const double phase = family * 2.4;
    return static_cast<float>(0.7 + 0.20 * std::sin(seconds * 2.3 + phase)
                                 + 0.10 * std::sin(seconds * 4.1 + phase * 2));
}

constexpr Rect spriteRect(const Piece& p, const Bulb& b, bool core) {
    Rect src = core ? b.core : b.ember;
    return {p.left + b.x + (core ? b.dx : 0), b.y + (core ? b.dy : 0), src.w, src.h};
}
}
