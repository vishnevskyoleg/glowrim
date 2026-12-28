#include "tests/support/test.hpp"
#include "core/form.hpp"
#include "core/snow.hpp"
#include "core/visibility.hpp"
#include <chrono>
#include <cstring>
using namespace glow;

static void visibility() {
    Settings s;
    s.snowfall = 2;
    SystemState st;
    st.now = 1000;
    st.screens = {{0,0,1920,1080},{1920,0,1920,1080}};
    const auto level = [&](std::size_t display) { return snowLevel(s,decide(s,st),display,st.now,false); };
    CHECK(level(0) == 2 && level(1) == 2 && level(2) == -1);
    st.windows = {{.frame=st.screens[0],.foreground=true}};
    CHECK(level(0) == -1 && level(1) == 2);
    st.windows.clear();
    for (bool* flag : {&st.asleep,&st.locked,&st.displayOff,&st.callInFront,&st.remote}) {
        *flag = true;
        CHECK(level(0) == -1 && level(1) == -1);
        *flag = false;
        CHECK(level(0) == 2 && level(1) == 2);
    }
    for (bool* flag : {&s.enabled,&s.snow,&st.animations}) {
        *flag = false;
        CHECK(level(0) == -1 && level(1) == -1);
        *flag = true;
    }
    s.hiddenUntil = 1001;
    CHECK(level(0) == -1);
    st.now = 1001;
    CHECK(level(0) == 2);
    s.calmUntil = 1002;
    CHECK(level(0) == -1);
    st.now = 1002;
    CHECK(snowLevel(s,decide(s,st),0,st.now,true) == -1);
    CHECK(level(0) == 2);
}

// A one-alpha corner expands the sampled area to the full tile, but at
// light intensity it contributes less than half a unit and rounds to zero.
static void transparentMargins() {
    Image sparse(192,192);
    for (int tile = 0; tile < 64; ++tile) {
        const int x = tile%8*24, y = tile/8*24;
        sparse.at(x+11,y+12).a = 255;
        sparse.at(x+4+tile%16,y+5+tile%13).a = 200;
    }
    Image padded = sparse;
    for (int tile = 0; tile < 64; ++tile) padded.at(tile%8*24,tile/8*24).a = 1;
    Snow tight(800,600,1.25,3,0,false,sparse), full(800,600,1.25,3,0,false,padded);
    Image a(800,600), b(800,600);
    for (int frame = 0; frame < 40; ++frame) {
        tight.setEco(frame >= 10 && frame < 20);
        full.setEco(frame >= 10 && frame < 20);
        tight.draw(a.px,frame/15.);
        full.draw(b.px,frame/15.);
        CHECK(!std::memcmp(a.px.data(),b.px.data(),a.px.size()*sizeof(Pixel)));
        CHECK(std::ranges::any_of(a.px,[](Pixel p) { return p.a != 0; }));
    }
}

// Only this rectangle is sent to Windows, so everything that changed must be inside it.
static void changedPart() {
    Image atlas(192,192);
    std::fill(atlas.px.begin(),atlas.px.end(),Pixel{255,239,222,255});
    Snow field(700,500,1,0,0,false,atlas);
    Image frame(700,500);
    CHECK((field.draw(frame.px,0) == Rect{0,0,700,500})); // the first one is whole
    Rect most;
    for (int k = 1; k <= 200; ++k) {
        const Image before = frame;
        if (k == 100) field.setEco(true);
        const Rect part = field.draw(frame.px,k/30.);
        most = unite(most,part);
        CHECK(part.x >= 0 && part.y >= 0 && part.right() <= 700 && part.bottom() <= 500);
        for (int y = 0; y < 500; ++y) for (int x = 0; x < 700; ++x)
            if (std::memcmp(&before.at(x,y),&frame.at(x,y),sizeof(Pixel)) && !part.contains(x,y)) { CHECK(!"a change outside"); return; }
    }
    CHECK(!most.empty());
}

// The snow waits while you type and goes on from the same place, it does not start again.
static void pause() {
    Image atlas(192,192);
    std::fill(atlas.px.begin(),atlas.px.end(),Pixel{255,239,222,255});
    Snow field(700,500,1,0,1,false,atlas);
    Image frame(700,500);
    for (int k = 0; k < 60; ++k) field.draw(frame.px,k/30.);
    const Image last = frame;
    std::fill(frame.px.begin(),frame.px.end(),Pixel{}); // a new window comes empty
    field.draw(frame.px,59/30.);
    CHECK(!std::memcmp(last.px.data(),frame.px.data(),frame.px.size()*sizeof(Pixel)));
    // An hour later: one step of 0.12 s, not an hour of falling.
    Snow twin(700,500,1,0,1,false,atlas);
    Image other(700,500);
    for (int k = 0; k < 60; ++k) twin.draw(other.px,k/30.);
    twin.draw(other.px,59/30.+.12);
    field.draw(frame.px,3600);
    CHECK(!std::memcmp(other.px.data(),frame.px.data(),frame.px.size()*sizeof(Pixel)));
}

int main(int argc, char** argv) {
    changedPart();
    pause();
    transparentMargins();
    visibility();
    Settings settings;
    CHECK(settings.snow && settings.snowfall == 0);
    CHECK(applyItem(settings,id::Snowfall,2) && applyItem(settings,id::Snow,0));
    CHECK(!settings.snow && settings.snowfall == 2);
    CHECK(parse(serialize(settings)).settings == settings);
    CHECK(resetSettings(settings).snow && resetSettings(settings).snowfall == 0);
    CHECK(!applyItem(settings,id::Snowfall,3));
    CHECK(parse(R"({"app":"Glowrim","format":1,"snowfall":-1})").settings.snowfall == 0);
    Image atlas(192,192);
    std::fill(atlas.px.begin(),atlas.px.end(),Pixel{255,239,222,255});
    if (argc == 3) atlas = RawArt(argv[1]).load(980);
    Snow large(3840,2160,1,0,2,false,atlas);
    CHECK(large.count() == 520);
    large.setEco(true);
    CHECK(large.count() == 208);
    for (int level : {0,1,2}) {
        Snow field(1920,1080,1,0,level,false,atlas), eco(1920,1080,1,0,level,true,atlas);
        CHECK(eco.count() < field.count());
        CHECK(field.count() == Snow(3840,2160,2,0,level,false,atlas).count());
        Image frame(1920,1080);
        field.draw(frame.px,0);
        const auto first = frame;
        field.draw(frame.px,0);
        CHECK(!std::memcmp(first.px.data(),frame.px.data(),frame.px.size()*4));
        field.draw(frame.px,1./15);
        const auto moving = frame;
        field.draw(frame.px,1./15);
        CHECK(!std::memcmp(moving.px.data(),frame.px.data(),frame.px.size()*4));
        const int n = argc == 3 ? 300 : 6;
        const auto start = std::chrono::steady_clock::now();
        for (int k = 1; k <= n; ++k) field.draw(frame.px,k/15.);
        const double ms = std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count()/n;
        CHECK(std::memcmp(first.px.data(),frame.px.data(),frame.px.size()*4));
        CHECK(std::ranges::all_of(frame.px,[](Pixel p) { return p.b == p.a && p.g <= p.a && p.r <= p.a; }));
        if (level == 0) CHECK(std::ranges::all_of(frame.px,[](Pixel p) { return p.a <= 61; }));
        // Switch at a frozen instant. Surviving flakes must stay in place and
        // removed ones may not leave ghosts. Restoring mains recovers every pixel.
        const auto full = frame;
        field.setEco(true);
        field.draw(frame.px,n/15.);
        CHECK(field.count() == eco.count());
        CHECK(std::ranges::equal(frame.px,full.px,[](Pixel a, Pixel b) { return a.a <= b.a; }));
        CHECK(std::memcmp(full.px.data(),frame.px.data(),frame.px.size()*4));
        field.setEco(false);
        field.draw(frame.px,n/15.);
        CHECK(!std::memcmp(full.px.data(),frame.px.data(),frame.px.size()*4));
        if (argc == 3) {
            std::printf("level %d, %zu flakes, %.3f ms/frame\n",level,field.count(),ms);
            std::ofstream out(std::string(argv[2])+std::to_string(level)+".bgra",std::ios::binary);
            out.write(reinterpret_cast<const char*>(&frame.w),4);
            out.write(reinterpret_cast<const char*>(&frame.h),4);
            out.write(reinterpret_cast<const char*>(frame.px.data()),std::streamsize(frame.px.size()*4));
        }
    }
    return DONE("snow");
}
