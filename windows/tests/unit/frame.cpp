// Draws a whole display without Windows: frame <raw art folder> <out.bgra> [w h scale model mode seconds]
// Without arguments only checks that the program starts, so ctest can run it everywhere.
#include "tests/support/test.hpp"
#include "core/blend.hpp"
#include "core/light.hpp"
#include <cstdlib>
using namespace glow;

int main(int count, char** arg) {
    if (count < 3) return DONE("frame (no artwork given)");
    auto number = [&](int i, double d) { return count > i ? std::atof(arg[i]) : d; };
    const int w = int(number(3,1920)), h = int(number(4,1080));
    const double scale = number(5,1);
    ScreenSpec screen{{0,0,w,h},{0,0,w,h-int(48*scale)},scale,0,true,L"1"};
    Look look;
    look.model = Model(int(number(6,2)));
    RawArt art(arg[1]);
    const Layout plan = layout(screen,look);
    const Canvas canvas = bake(plan,look,scale,art);
    LightEngine light(plan,{Mode(int(number(7,3)))});
    light.frame(number(8,5));
    Image full(w,h);
    for (int i = 0; i < int(canvas.panels.size()); ++i) {
        const Rect r = canvas.panels[std::size_t(i)].rect;
        std::vector<Pixel> out(std::size_t(r.w)*std::size_t(r.h));
        const Rect dirty = Blender(canvas,i).draw(out,light.lamps(),light.buckets(),{});
        CHECK(dirty == (Rect{0,0,r.w,r.h}));
        for (int y = 0; y < r.h; ++y) for (int x = 0; x < r.w; ++x) {
            const Pixel p = out[std::size_t(y)*std::size_t(r.w)+std::size_t(x)];
            CHECK(p.b <= p.a && p.g <= p.a && p.r <= p.a);
            full.at(r.x+x,r.y+y) = p;
        }
    }
    std::ofstream file(arg[2],std::ios::binary);
    const std::int32_t size[2]{w,h};
    file.write(reinterpret_cast<const char*>(size),8);
    file.write(reinterpret_cast<const char*>(full.px.data()),std::streamsize(full.px.size()*4));
    CHECK(bool(file));
    std::printf("%zu pieces, %zu lamps, %zu panels\n",plan.placements.size(),plan.lamps.size(),plan.panels.size());
    return DONE("frame");
}
