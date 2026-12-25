#include "tests/support/test.hpp"
#include "core/slide.hpp"
#include <cmath>
using namespace glow;

static WindowInfo window(Rect frame) { WindowInfo w; w.frame = frame; w.caption = true; return w; }

static void taken() {
    const std::vector<Rect> screens{{0,0,1920,1080},{1920,0,2560,1440}};
    const std::vector<Rect> work{{0,0,1920,1032},{1920,0,2560,1392}};
    using Up = std::vector<bool>;
    const auto up = [&](std::vector<WindowInfo> w) { return topTaken(screens,work,w); };
    const WindowInfo big = window(work[0]), second = window(work[1]);
    CHECK((up({}) == Up{false,false}));
    CHECK((up({big}) == Up{true,false}));
    CHECK((up({second,big}) == Up{true,true}));
    CHECK((up({window({0,4,1920,900})}) == Up{true,false}));
    CHECK((up({window({0,5,1920,900})}) == Up{false,false}));
    CHECK((up({window({0,0,960,1032})}) == Up{false,false}));   // half of the display
    CHECK((up({window({100,100,400,300}),big}) == Up{true,false})); // a small window before the maximized one
    CHECK((up({window({40,40,1800,900}),big}) == Up{false,false})); // a large one hides it
    WindowInfo other = window({40,40,1800,900});
    for (bool WindowInfo::* flag : {&WindowInfo::shell,&WindowInfo::clickThrough,&WindowInfo::owned,&WindowInfo::tool,&WindowInfo::topmost}) {
        WindowInfo w = other;
        w.*flag = true;
        CHECK((up({w,big}) == Up{true,false}));
        w = big;
        w.*flag = true;
        CHECK((up({w}) == Up{false,false}));
    }
    WindowInfo desktop = window({0,0,4480,1440});
    desktop.desktop = true;
    CHECK((up({desktop,big}) == Up{false,false})); // Show desktop
    CHECK(topTaken({},{},std::vector{big}).empty());

    Settings s;
    SystemState st;
    st.screens = screens;
    st.work = work;
    st.windows = {big};
    CHECK((decide(s,st).topUp == Up{true,false}));
    s.hideInFullScreen = false;
    CHECK((decide(s,st).topUp == Up{true,false}) && decide(s,st).recheck);
    s.edges = EdgeBottom;
    CHECK(decide(s,st).topUp.empty());
}

static void geometry() {
    for (double scale : {1.,1.5,2.}) for (Rect work : {Rect{0,0,1920,1032},Rect{0,48,3840,2064},Rect{60,0,1300,300}}) {
        const double depth = 110*scale;
        const Slide s(depth,work,scale);
        CHECK(s.travel() > 0 && s.bottom() <= work.y+work.h/2+1);
        if (work.h > 1000) CHECK(std::abs(s.travel()-(depth*.92-15*scale)) <= .5);
        for (double up : {0.,s.travel()/3,s.travel()}) {
            CHECK(std::abs(s.source(work.y,up)-(work.y+up)) < 1e-9);
            CHECK(std::abs(s.source(s.bottom()-1e-7,up)-s.bottom()) < 1e-3); // no jump where it ends
            CHECK(s.source(s.bottom()+7,up) == s.bottom()+7);
            for (double y = work.y; y < s.bottom(); ++y) {
                const double step = s.source(y+1,up)-s.source(y,up);
                CHECK(step >= .59 && step <= 1.0001);
            }
        }
    }
    CHECK(Slide(0,{0,0,1920,1032},1).travel() == 0 && Slide(10,{0,0,1920,1032},1).travel() == 0);
}

static void picture() {
    // A top panel and one side panel under it, one colour per row. The sign and the bottom stay out.
    const Rect work{0,0,400,1000};
    Slide s(100,work,1);
    std::vector<PanelCanvas> panels(4);
    panels[0].rect = {0,0,400,100}; panels[0].edge = EdgeTop;
    panels[1].rect = {0,100,100,800}; panels[1].edge = EdgeLeft;
    panels[2].rect = {0,900,400,100}; panels[2].edge = EdgeBottom;
    panels[3].rect = {150,60,100,80}; panels[3].edge = 0;
    CHECK(s.moves(panels[0]) && s.moves(panels[1]) && !s.moves(panels[2]) && !s.moves(panels[3]));
    std::vector<Image> rest;
    for (std::size_t i = 0; i < 4; ++i) {
        Image p(panels[i].rect.w,panels[i].rect.h);
        for (int y = 0; y < p.h; ++y) for (int x = 0; x < p.w; ++x) {
            const auto v = std::uint8_t((panels[i].rect.y+y)/4);
            p.at(x,y) = i == 3 ? Pixel{255,255,255,255} : Pixel{v,v,v,255};
        }
        rest.push_back(s.moves(panels[i]) ? std::move(p) : Image());
    }
    for (double up : {.25,s.travel()/2,s.travel()}) for (std::size_t i : {0u,1u}) {
        const Rect r = panels[i].rect;
        Image out(r.w,r.h);
        for (auto& p : out.px) p = {9,9,9,9};
        s.draw(out.px,panels,i,rest,up);
        for (int y = 0; y < r.h; ++y) {
            const Pixel p = out.at(20,y);
            const double from = s.source(r.y+y+.5,up);
            if (from < 898) CHECK(p.a >= 254 && std::abs(p.g-from/4) <= 1.6);
            for (int x = 0; x < r.w; ++x) CHECK(out.at(x,y).g <= out.at(x,y).a);
            // Away from the side there is nothing under the top branch.
            if (i == 0 && from > 101.5) CHECK(out.at(300,y).a == 0);
        }
    }
    Image out(400,100);
    s.draw(out.px,panels,0,rest,0); // at rest nothing is lost
    CHECK(std::ranges::equal(out.px,rest[0].px,[](Pixel a, Pixel b) { return a.g == b.g && a.a == b.a; }));
}

int main() {
    taken();
    geometry();
    picture();
    return DONE("slide");
}
