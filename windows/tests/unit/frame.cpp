// Draws a whole display without Windows: frame <raw art folder> <out.bgra> [w h scale model mode seconds sign russian up]
// Without arguments only checks that the program starts, so ctest can run it everywhere.
#include "tests/support/test.hpp"
#include "core/blend.hpp"
#include "core/light.hpp"
#include "core/sign.hpp"
#include "core/slide.hpp"
#include <chrono>
#include <cstdlib>
using namespace glow;

int main(int count, char** arg) {
    if (count < 3) return DONE("frame (no artwork given)");
    auto number = [&](int i, double d) { return count > i ? std::atof(arg[i]) : d; };
    const int w = int(number(3,1920)), h = int(number(4,1080));
    const double scale = number(5,1);
    ScreenSpec screen{{0,0,w,h},{0,0,w,h-int(48*scale)},scale,0,true,L"1"};
    screen.sign = true;
    Look look;
    look.model = Model(int(number(6,2)));
    look.sign = signResource(Sign(int(number(9,0))),number(10,0) > 0);
    RawArt art(arg[1]);
    Layout plan = layout(screen,look);
    Canvas canvas = bake(plan,look,scale,art);
    addSign(plan,canvas,screen,look,art);
    LightEngine light(plan,{Mode(int(number(7,3)))});
    light.frame(number(8,5));
    Image full(w,h);
    std::vector<Image> panels;
    for (int i = 0; i < int(canvas.panels.size()); ++i) {
        const Rect r = canvas.panels[std::size_t(i)].rect;
        Image& out = panels.emplace_back(r.w,r.h);
        const Rect dirty = Blender(canvas,i).draw(out.px,light.lamps(),light.buckets(),{});
        CHECK(dirty == (Rect{0,0,r.w,r.h}));
    }
    Slide slide(plan.depth,screen.work,scale);
    const double up = number(11,0)*slide.travel();
    if (up > 0) {
        std::vector<Image> rest(panels);
        const auto start = std::chrono::steady_clock::now();
        for (std::size_t i = 0; i < panels.size(); ++i)
            if (slide.moves(canvas.panels[i])) slide.draw(panels[i].px,canvas.panels,i,rest,up);
        std::printf("slide %.0f px, %.1f ms\n",up,std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count()*1000);
    }
    for (std::size_t i = 0; i < panels.size(); ++i) {
        const Rect r = canvas.panels[i].rect;
        for (int y = 0; y < r.h; ++y) for (int x = 0; x < r.w; ++x) {
            const Pixel p = panels[i].at(x,y);
            CHECK(p.b <= p.a && p.g <= p.a && p.r <= p.a);
            Pixel& q = full.at(r.x+x,r.y+y);
            const auto over = [&](std::uint8_t a, std::uint8_t b) { return std::uint8_t(std::min(255,a+b*(255-p.a)/255)); };
            q = {over(p.b,q.b),over(p.g,q.g),over(p.r,q.r),over(p.a,q.a)}; // the sign lies over the branch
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
