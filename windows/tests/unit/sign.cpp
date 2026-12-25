#include "tests/support/test.hpp"
#include "core/blend.hpp"
#include "core/light.hpp"
#include "core/sign.hpp"
#include "models.inc"
#include <cmath>
using namespace glow;

// Pictures of the right size: a flat board and a flat light.
struct FlatArt : ArtSource {
    std::vector<int> asked;
    Image load(int id) override {
        asked.push_back(id);
        for (const auto& s : generated::signs) if (id == s.id || id == s.id+1) {
            Image out(s.width,s.height);
            for (auto& p : out.px) p = id == s.id ? Pixel{40,80,120,128} : Pixel{100,150,200,200};
            return out;
        }
        throw std::runtime_error("another picture");
    }
};

int main() {
    CHECK(signResource(Sign::None,true) == 0 && signResource(Sign::Wire,true) != signResource(Sign::Wire,false));
    CHECK(signResource(Sign::Neon,true) == signResource(Sign::Neon,false));
    CHECK(signResource(Sign::Marquee,true) == signResource(Sign::Marquee,false));
    int seen = 0;
    for (Sign style : {Sign::Marquee,Sign::Neon,Sign::Wire}) for (bool russian : {false,true})
        for (Rect size : {Rect{0,0,1920,1080},Rect{-3840,-200,3840,2160},Rect{0,0,1080,1920},Rect{0,0,1366,768}})
            for (double scale : {1.,1.5,2.}) {
                ScreenSpec screen{size,size,scale,0,true,L"1"};
                screen.work.x += 48; screen.work.w -= 48; // the taskbar is on the left
                screen.sign = true;
                Look look;
                look.sign = signResource(style,russian);
                Layout plan;
                plan.depth = int(std::lround(size.h*.09));
                const auto* info = &generated::signs[0];
                for (const auto& s : generated::signs) if (s.id == look.sign) info = &s;
                CHECK(info->id == look.sign);
                const Rect r = signRect(plan,screen,look);
                const double k = double(r.w)/info->width;
                CHECK(std::abs(info->signWidth*k-screen.work.w*.26) < 2);      // 26% of the display, as on Mac
                CHECK(std::abs(r.y+info->pad*k-plan.depth*.78) < 2);
                CHECK(std::abs(r.x+r.w/2.-(48+screen.work.w/2.)) <= 1);        // in the middle of the free area
                CHECK(std::abs(double(r.w)/r.h-double(info->width)/info->height) < .05);
                CHECK(r.x >= 0 && r.right() <= size.w && r.bottom() <= size.h);
                ++seen;
                if (size.w != 1366) continue;

                Canvas canvas;
                FlatArt art;
                addSign(plan,canvas,screen,look,art);
                CHECK(art.asked.size() == 2 && canvas.panels.size() == 1 && plan.lamps.size() == 16);
                CHECK(canvas.panels[0].rect == r && canvas.panels[0].edge == 0);
                int width = 0;
                for (const auto& s : canvas.sprites) { width += s.w; CHECK(s.h == r.h); }
                CHECK(width == r.w); // slices without gaps
                // Dark lamps leave the board, bright ones light it, all pixels stay premultiplied.
                Blender blender(canvas,0);
                Image out(r.w,r.h);
                std::vector<float> lamps(16,0.f);
                blender.draw(out.px,lamps,{},{});
                const Pixel dark = out.at(r.w/2,r.h/2);
                CHECK(std::abs(dark.a-128) <= 1 && std::abs(dark.r-60) <= 1);
                lamps[8] = 1;
                const Rect dirty = blender.draw(out.px,lamps,{},{});
                CHECK(!dirty.empty());
                CHECK(out.at(r.w*17/32,r.h/2).r > dark.r+50 && out.at(r.w/4,r.h/2).r == dark.r);
                for (const Pixel& p : out.px) CHECK(p.b <= p.a && p.g <= p.a && p.r <= p.a);
                // Every pattern runs on it.
                for (Mode m : orderedModes) {
                    LightEngine light(plan,{m});
                    light.frame(3);
                    CHECK(light.lamps().size() == 16);
                    for (float v : light.lamps()) CHECK(v >= 0 && v <= 1.5f);
                }
            }
    CHECK(seen == 72);

    // No sign: switched off, another display, no top branch.
    ScreenSpec screen{{0,0,1920,1080},{0,0,1920,1032},1,0,true,L"1"};
    screen.sign = true;
    Layout plan;
    plan.depth = 100;
    Look look;
    CHECK(signRect(plan,screen,look).empty());
    look.sign = signResource(Sign::Wire,true);
    CHECK(!signRect(plan,screen,look).empty());
    look.edges = EdgeAll & ~EdgeTop;
    CHECK(signRect(plan,screen,look).empty());
    look.edges = EdgeAll;
    screen.sign = false;
    Canvas canvas;
    FlatArt art;
    addSign(plan,canvas,screen,look,art);
    CHECK(canvas.panels.empty() && plan.lamps.empty() && art.asked.empty());
    return DONE("sign");
}
