#pragma once
// Shared plain types. No windows.h in core/: everything here is built and tested on Mac too.
#include <algorithm>
#include <cstdint>
#include <memory>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace glow {
// Physical pixels, y goes down. Screen rectangles use virtual desktop coordinates and may be negative.
struct Rect {
    int x = 0, y = 0, w = 0, h = 0;
    int right() const { return x + w; }
    int bottom() const { return y + h; }
    bool empty() const { return w <= 0 || h <= 0; }
    bool contains(int px, int py) const { return px >= x && py >= y && px < right() && py < bottom(); }
    bool operator==(const Rect&) const = default;
};
inline Rect intersect(Rect a, Rect b) {
    const int x = std::max(a.x,b.x), y = std::max(a.y,b.y);
    const int r = std::min(a.right(),b.right()), d = std::min(a.bottom(),b.bottom());
    return r > x && d > y ? Rect{x,y,r-x,d-y} : Rect{};
}
inline Rect unite(Rect a, Rect b) {
    if (a.empty()) return b;
    if (b.empty()) return a;
    const int x = std::min(a.x,b.x), y = std::min(a.y,b.y);
    return {x,y,std::max(a.right(),b.right())-x,std::max(a.bottom(),b.bottom())-y};
}
struct RectF { double x = 0, y = 0, w = 0, h = 0; };

struct Pixel { std::uint8_t b, g, r, a; };
static_assert(sizeof(Pixel) == 4);

struct Image {
    int w = 0, h = 0;
    std::vector<Pixel> px; // top-down rows without padding
    Image() = default;
    Image(int width, int height) : w(width), h(height), px(std::size_t(width)*std::size_t(height)) {}
    Pixel& at(int x, int y) { return px[std::size_t(y)*std::size_t(w)+std::size_t(x)]; }
    const Pixel& at(int x, int y) const { return px[std::size_t(y)*std::size_t(w)+std::size_t(x)]; }
};

// The numbers are stored in the settings file and must not change.
enum class Model { Fir = 0, Cedar, Spruce, SnowSilver, WhiteSnow, SpruceCluster };
enum class Mode { Steady = 0, Breathe, Chase, Twinkle, Wave, Sparks, Candle, Festive = 8 }; // as in Settings.swift
enum class Thickness { Slim = 0, Medium, Lush };
enum class Speed { Slow = 0, Normal, Fast };
enum class Sign { None = 0, Marquee, Neon, Wire };
enum class Backdrop { Auto = 0, Dark, Light };
enum class Language { Auto = 0, Russian, English, Kazakh, German, Spanish, French, Italian, Polish, Portuguese,
                      Japanese, ChineseSimplified, ChineseTraditional };
inline constexpr Language lastLanguage = Language::ChineseTraditional; // new ones go to the end, strings.cpp lists them in the same order
enum Edge : unsigned { EdgeTop = 1, EdgeRight = 2, EdgeBottom = 4, EdgeLeft = 8, EdgeAll = 15 };

inline constexpr Mode orderedModes[] = {Mode::Twinkle, Mode::Steady, Mode::Candle, Mode::Breathe,
                                        Mode::Wave, Mode::Sparks, Mode::Chase, Mode::Festive};
constexpr double fraction(Thickness t) { return t == Thickness::Slim ? .065 : t == Thickness::Lush ? .12 : .095; }
constexpr double factor(Speed s) { return s == Speed::Slow ? 1.5 : s == Speed::Fast ? .67 : 1; }

// Same generator as SplitMix in Garland.swift: equal seeds give equal garlands on Mac and Windows.
struct SplitMix {
    std::uint64_t state;
    explicit SplitMix(std::uint64_t seed) : state(seed) {}
    double next() {
        state += 0x9E3779B97F4A7C15ull;
        std::uint64_t z = state;
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
        z ^= z >> 31;
        return double(z >> 11) / double(1ull << 53);
    }
};
}
