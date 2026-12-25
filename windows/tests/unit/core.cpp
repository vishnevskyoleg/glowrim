#include "tests/support/test.hpp"
#include "core/displays.hpp"
#include "core/visibility.hpp"
#include "core/light.hpp"
using namespace glow;

int main() {
    CHECK(models().size() == 6);
    for (const auto& m : models()) {
        CHECK(&info(m.model) == &m && m.strips.size() >= 2 && m.corner.arm > 0);
        for (const auto& s : m.strips) CHECK(s.height == pieceHeight && !s.sprites.empty());
    }
    constexpr Pixel p = premultiply({10,65,120,128});
    CHECK(p.b == 5 && p.g == 33 && p.r == 60 && p.a == 128);
    CHECK(contactShadow({1,2,3,4}).a == 3 && wideShadow({1,2,3,4}).a == 2);
    SplitMix r(17);
    for (int i = 0; i < 1000; ++i) { const double v = r.next(); CHECK(v >= 0 && v < 1); }
    CHECK(intersect({0,0,10,10},{5,5,10,10}) == (Rect{5,5,5,5}));
    CHECK(intersect({0,0,5,5},{5,0,5,5}).empty());
    ScreenSpec screen{{0,0,1920,1080},{0,0,1920,1032},1,0,true,L"1"};
    const Layout l = layout(screen,{});
    CHECK(!l.lamps.empty() && l.panels.size() >= 4);
    LightEngine e(l,{});
    e.frame(1);
    CHECK(e.lamps().size() == l.lamps.size() && e.buckets().size() == l.buckets.size());
    return DONE("core");
}
