// Compares the blender with the plain definition of a frame, pixel by pixel, and checks partial repaints.
#include "tests/support/test.hpp"
#include "core/blend.hpp"
#include <cmath>
#include <cstdlib>
using namespace glow;

namespace {
SplitMix rnd(7);
int upTo(int n) { return int(rnd.next()*n); }
Pixel any(double empty) {
    if (rnd.next() < empty) return {};
    const int a = upTo(256);
    return {std::uint8_t(upTo(a+1)),std::uint8_t(upTo(a+1)),std::uint8_t(upTo(a+1)),std::uint8_t(a)};
}
Image picture(int w, int h, double empty) { Image i(w,h); for (Pixel& p : i.px) p = any(empty); return i; }

Canvas random(int w, int h) {
    Canvas c;
    for (int i = 0; i < 12; ++i) c.sprites.push_back(picture(3+upTo(30),3+upTo(30),.3));
    PanelCanvas p;
    p.rect = {100,50,w,h};
    p.still = picture(w,h,.4);
    p.glow = picture(w,h,.2);
    for (int i = 0; i < 40; ++i) {
        LampDraw l{i,upTo(12),upTo(12)};
        l.emberX = upTo(w+40)-20; l.emberY = upTo(h+40)-20;
        l.coreX = l.emberX+3; l.coreY = l.emberY+2;
        p.lamps.push_back(l);
    }
    const bool wide = w > h;
    for (int i = 0, at = 0; at < (wide ? w : h); ++i) {
        const int n = std::min(110+upTo(60),(wide ? w : h)-at);
        p.buckets.push_back({i,wide ? Rect{at,0,n,h} : Rect{0,at,w,n}});
        at += n;
    }
    c.panels.push_back(std::move(p));
    return c;
}

// The definition: glow, needles, embers, cores, dimming.
void put(Pixel& q, Pixel p, double k) {
    const unsigned m = unsigned(std::clamp(k,0.,1.)*255+.5);
    const unsigned rest = 255u-multiply(p.a,m);
    auto f = [&](unsigned a, unsigned b) { return std::uint8_t(multiply(a,m)+multiply(b,rest)); };
    q = {f(p.b,q.b),f(p.g,q.g),f(p.r,q.r),f(p.a,q.a)};
}
std::vector<Pixel> plain(const Canvas& c, const std::vector<float>& lamps, const std::vector<float>& buckets, const Hover& hover) {
    const PanelCanvas& p = c.panels[0];
    std::vector<Pixel> out(p.still.px.size());
    auto at = [&](int x, int y) -> Pixel& { return out[std::size_t(y)*std::size_t(p.rect.w)+std::size_t(x)]; };
    for (const auto& b : p.buckets) for (int y = b.rect.y; y < b.rect.bottom(); ++y) for (int x = b.rect.x; x < b.rect.right(); ++x)
        put(at(x,y),p.glow.at(x,y),buckets[std::size_t(b.bucket)]);
    for (std::size_t i = 0; i < out.size(); ++i) put(out[i],p.still.px[i],1);
    for (bool core : {false,true}) for (const auto& l : p.lamps) {
        const Image& s = c.sprites[std::size_t(core ? l.core : l.ember)];
        const int x0 = core ? l.coreX : l.emberX, y0 = core ? l.coreY : l.emberY;
        for (int y = 0; y < s.h; ++y) for (int x = 0; x < s.w; ++x)
            if (Rect{0,0,p.rect.w,p.rect.h}.contains(x0+x,y0+y)) put(at(x0+x,y0+y),s.at(x,y),lamps[std::size_t(l.lamp)]);
    }
    for (int y = 0; y < p.rect.h; ++y) for (int x = 0; x < p.rect.w; ++x) {
        const double d = (p.rect.w > p.rect.h ? x-hover.x : y-hover.y)/hover.scale;
        const auto k = unsigned((1-(1-hoverOpacity(d))*hover.strength)*255+.5);
        Pixel& q = at(x,y);
        q = {multiply(q.b,k),multiply(q.g,k),multiply(q.r,k),multiply(q.a,k)};
    }
    return out;
}
int difference(const std::vector<Pixel>& a, const std::vector<Pixel>& b) {
    int most = 0;
    for (std::size_t i = 0; i < a.size(); ++i)
        most = std::max({most,std::abs(a[i].b-b[i].b),std::abs(a[i].g-b[i].g),std::abs(a[i].r-b[i].r),std::abs(a[i].a-b[i].a)});
    return most;
}
void values(std::vector<float>& v) { for (float& x : v) x = float(rnd.next()); }

void frames(int w, int h) {
    const Canvas c = random(w,h);
    std::vector<float> lamps(40), buckets(c.panels[0].buckets.size());
    std::vector<Pixel> out(std::size_t(w)*std::size_t(h),Pixel{9,9,9,9});
    Blender blender(c,0);
    values(lamps); values(buckets);
    Hover hover;
    CHECK(blender.draw(out,lamps,buckets,hover) == (Rect{0,0,w,h}));
    CHECK(difference(out,plain(c,lamps,buckets,hover)) == 0);
    CHECK(blender.draw(out,lamps,buckets,hover).empty());
    for (int n = 0; n < 60; ++n) {
        const auto before = out;
        if (n % 3 != 2) for (int i = 0; i < 1+n%5; ++i) lamps[std::size_t(upTo(40))] = n % 7 ? float(rnd.next()) : 0.f;
        if (n % 4 == 0) buckets[std::size_t(upTo(int(buckets.size())))] = float(rnd.next());
        if (n % 3 == 2) hover = {rnd.next()*w,rnd.next()*h,n % 2 ? rnd.next() : 1,1+rnd.next()};
        if (n % 10 == 9) hover = {};
        const Rect r = blender.draw(out,lamps,buckets,hover);
        CHECK(difference(out,plain(c,lamps,buckets,hover)) <= 1);
        // Nothing outside the returned rectangle has moved.
        int moved = 0;
        for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) if (!r.contains(x,y)) {
            const std::size_t i = std::size_t(y)*std::size_t(w)+std::size_t(x);
            moved += before[i].a != out[i].a || before[i].r != out[i].r;
        }
        CHECK(moved == 0);
    }
    blender.invalidate();
    CHECK(blender.draw(out,lamps,buckets,hover) == (Rect{0,0,w,h}));
    CHECK(difference(out,plain(c,lamps,buckets,hover)) <= 1);
}

void small() {
    // Fully transparent stays transparent, one lamp repaints one tile, faint steps of the glow do not repaint.
    Canvas c;
    c.sprites.push_back(Image(10,10));
    std::ranges::fill(c.sprites[0].px,Pixel{10,20,30,40});
    PanelCanvas p;
    p.rect = {0,0,640,20};
    p.still = Image(640,20);
    p.glow = Image(640,20);
    p.glow.px[0] = {5,10,20,25};
    p.lamps.push_back({0,0,-1,200,5,0,0});
    p.buckets.push_back({0,{0,0,640,20}});
    c.panels.push_back(p);
    Blender b(c,0);
    std::vector<Pixel> out(640*20);
    b.draw(out,std::vector<float>{0},std::vector<float>{0.f},{});
    CHECK(std::ranges::all_of(out,[](Pixel q) { return !q.a && !q.r && !q.g && !q.b; }));
    b.draw(out,std::vector<float>{0},std::vector<float>{.5f},{});
    CHECK(b.draw(out,std::vector<float>{1},std::vector<float>{.53f},{}) == (Rect{192,0,64,20}));
    CHECK(out[5*640+200].r == 30 && out[5*640+199].a == 0);
    CHECK(b.draw(out,std::vector<float>{1},std::vector<float>{.7f},{}) == (Rect{0,0,640,20}));
}

void hover() {
    CHECK(hoverOpacity(0) == .25 && hoverOpacity(-60) == .25 && hoverOpacity(150) == 1 && hoverOpacity(-1e6) == 1);
    CHECK(std::abs(hoverOpacity(105)-.625) < 1e-12 && hoverOpacity(105) == hoverOpacity(-105));
    for (int d = 0; d < 200; ++d) CHECK(hoverOpacity(d) <= hoverOpacity(d+1));
    HoverFade f;
    double t = 100, v = f.update(true,t);
    CHECK(v == 0);
    for (int i = 0; i < 3; ++i) v = f.update(true,t += .0667);
    CHECK(v == 1);
    const double left = t;
    while (t < left+.5) CHECK(f.update(false,t += .0667) == 1);   // waits
    while (t < left+1.05) v = f.update(false,t += .0667);
    CHECK(v == 0);
}
}

int main() {
    hover();
    small();
    frames(700,90);
    frames(70,500);
    frames(333,41);
    frames(3,65);
    return DONE("blend");
}
