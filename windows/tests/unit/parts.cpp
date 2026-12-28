// The snow of a 4K display goes to Windows in parts. What Windows then shows must be the same picture.
#include "tests/support/test.hpp"
#include "core/parts.hpp"
#include "core/snow.hpp"
#include <cstring>
using namespace glow;
namespace {
struct Window { // keeps what it was given, like a layered window
    Image seen;
    std::int64_t given = 0;
    Window(int w, int h) : seen(w,h) {}
    void take(const Image& from, Rect r) {
        for (int y = r.y; y < r.bottom(); ++y)
            std::memcpy(&seen.at(r.x,y),&from.at(r.x,y),std::size_t(r.w)*sizeof(Pixel));
        given += std::int64_t(r.w)*r.h;
    }
};
bool same(const Image& a, const Image& b) { return !std::memcmp(a.px.data(),b.px.data(),a.px.size()*sizeof(Pixel)); }
bool within(Rect in, Rect out) { return unite(in,out) == out; }
}
static void film(const Image& atlas, int w, int h, double dpi, int level, int frames) {
    Snow snow(w,h,dpi,0,level,false,atlas);
    Image picture(w,h);
    Window window(w,h);
    Parts parts;
    window.take(picture,{0,0,w,h});
    window.take(picture,snow.draw(picture.px,0));
    CHECK(snow.changes().empty());
    window.take(picture,{0,0,w,h});
    window.given = 0;
    std::int64_t whole = 0;
    double now = 0;
    for (int k = 1; k <= frames; ++k) {
        // Battery and back, a pause, a night of sleep, a frozen clock.
        if (k == frames/4) snow.setEco(true);
        if (k == frames/2) snow.setEco(false);
        now += k == frames/3 ? 3600 : k%11 == 0 ? 0 : 1./30;
        const Rect all = snow.draw(picture.px,now);
        whole += std::int64_t(all.w)*all.h;
        std::vector<Rect> flakes(snow.changes().begin(),snow.changes().end());
        const auto cut = parts.split(snow.changes(),32,std::int64_t(w)*h/128);
        CHECK(cut.size() <= 32);
        for (std::size_t i = 0; i < cut.size(); ++i) {
            CHECK(within(cut[i],{0,0,w,h}));
            for (std::size_t j = 0; j < i; ++j) CHECK(intersect(cut[i],cut[j]).empty());
        }
        for (const Rect& f : flakes) if (!f.empty())
            CHECK(std::ranges::count_if(cut,[&](Rect r) { return within(f,r); }) == 1); // never a half of a flake
        for (const Rect& r : cut) window.take(picture,r);
        if (!same(window.seen,picture)) { CHECK(!"another picture"); return; }
    }
    CHECK(window.given <= whole);
    std::printf("%dx%d at %.0f%%, level %d: %.0f%% of the bytes\n",w,h,dpi*100,level,100.*double(window.given)/double(whole));
    if (w == 3840 && dpi == 2 && level == 0) CHECK(window.given*4 < whole);
}
static void shapes() {
    Parts parts;
    CHECK(parts.split({},8,1).empty());
    std::vector<Rect> none(3);
    CHECK(parts.split(none,8,1).empty());
    std::vector<Rect> corners{{0,0,10,10},{90,0,10,10},{},{0,90,10,10},{90,90,10,10}};
    CHECK(parts.split(corners,8,1).size() == 4);
    CHECK(parts.split(corners,1,1).size() == 1);
    CHECK(parts.split(corners,8,1'000'000).size() == 1);
    std::vector<Rect> cross{{0,40,100,20},{40,0,20,100}};
    CHECK(parts.split(cross,8,1).size() == 1); // they touch
    std::vector<Rect> twice(100,Rect{5,5,7,7});
    CHECK(parts.split(twice,8,1).size() == 1);
}
int main(int argc, char** argv) {
    shapes();
    Image atlas(192,192);
    std::fill(atlas.px.begin(),atlas.px.end(),Pixel{255,239,222,255});
    if (argc == 2) atlas = RawArt(argv[1]).load(980);
    for (int level : {0,1,2}) {
        film(atlas,3840,2160,2,level,argc == 2 ? 600 : 40);
        film(atlas,3840,2160,1,level,argc == 2 ? 200 : 20);
        film(atlas,900,1600,1.5,level,argc == 2 ? 600 : 100);
    }
    return DONE("parts");
}
