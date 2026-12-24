#include "pieces.hpp"
#include <cstdio>
#include <cstdlib>

using namespace scene;
#define CHECK(test) do { if (!(test)) { std::fprintf(stderr, "Failed line %d: %s\n", __LINE__, #test); return 1; } } while (false)

int main() {
    constexpr Pixel half{10,65,120,128};
    constexpr auto base = decode(half, Layer::Base);
    CHECK(base.b == 5 && base.g == 33 && base.r == 60 && base.a == 128);
    CHECK(decode(half, Layer::Atlas).r == 120 && decode(half, Layer::Glow).g == 65);
    CHECK(decode(half, Layer::Wide).a == 65 && decode(half, Layer::Contact).a == 120);
    for (unsigned a = 0; a < 256; ++a) {
        for (unsigned c = 0; c < 256; ++c) {
            const auto src = multiply(c,a);
            CHECK(src <= a);
            for (auto bg : {0u, 127u, 255u}) {
                const auto expected = (c*a + bg*(255-a) + 127)/255;
                CHECK(std::abs(int(src + multiply(bg,255-a)) - int(expected)) <= 1);
                if (a == 0) CHECK(src + multiply(bg,255-a) == bg);
            }
        }
    }
    CHECK(strip.left == 445 - 149 && strip.left + strip.width <= width / scale);
    CHECK(corner.bulbs.size() == 6 && strip.bulbs.size() == 6);
    for (const auto& p : {corner, strip}) {
        for (const auto& b : p.bulbs) {
            const auto core = spriteRect(p,b,true);
            auto x = (core.x + core.w/2)*scale, y = (core.y + core.h/2)*scale;
            CHECK(x > 0 && x < width && y > 0 && y < height);
        }
    }
    for (int i = 0; i < 600; ++i) {
        CHECK(light(false, i, 1) == 1.f);
        const auto l = light(true, double(i)/fps, 0);
        CHECK(l >= .399f && l <= 1.f);
    }
    CHECK(light(true,0,0) != light(true,1,0));
    CHECK(light(true,0,0) != light(true,0,1));
    std::puts("OK: alpha, layer channels, layout, light");
}
