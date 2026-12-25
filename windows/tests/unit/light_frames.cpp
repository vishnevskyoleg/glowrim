// Compares the light with frames of the real Mac code (light_mac.inc, made by tests/light/mac.sh).
// light_frames_test <out> <mode,speed,perimeter,fps,frames,lamps,ignite,later speed,go out>... writes raw frames
// for that script, light_frames_test <out> @<file> writes moments of the reference garland.
#include "tests/support/test.hpp"
#include "core/light.hpp"
#include <cmath>
#include <iterator>
#include <sstream>
using namespace glow;

namespace {
// The same garland as in tests/light/mac.swift.
Layout garland(int count, double perimeter) {
    SplitMix r(42);
    Layout l;
    l.perimeter = perimeter;
    for (int i = 0; i < count; ++i) {
        Lamp u;
        u.s = (i+r.next())/count*perimeter-10;
        u.family = 123456+i/5*37;
        u.j = r.next();
        u.g = .88+r.next()*.12;
        u.channel = i%4;
        l.lamps.push_back(u);
    }
    for (int b = 0; b < count/8; ++b) {
        Bucket k;
        for (int i = 0; i < 8; ++i) k.lamps.push_back(b*8+i);
        l.buckets.push_back(k);
    }
    return l;
}
// The time of the tested mode starts at 1000.
LightEngine start(const Layout& l, LightStyle style, bool ignite) {
    LightEngine::restartClock();
    LightEngine other(l,{style.mode == Mode::Steady ? Mode::Wave : Mode::Steady});
    other.frame(1000);
    LightEngine e(l,{style.mode == Mode::Steady ? Mode::Wave : Mode::Steady});
    e.setStyle(style,1000);
    if (ignite) e.ignite(1000);
    return e;
}
void write(std::ofstream& out, std::span<const float> v) {
    out.write(reinterpret_cast<const char*>(v.data()),std::streamsize(v.size_bytes()));
}
int reference(std::ofstream& out, const char* name) {
    std::ifstream in(name);
    int lamps = 0, moments = 0, cases = 0;
    in >> lamps >> moments >> cases;
    std::vector<Lamp> list(static_cast<std::size_t>(lamps));
    for (Lamp& u : list) in >> u.s >> u.family >> u.j >> u.channel;
    std::vector<double> times(static_cast<std::size_t>(moments));
    for (double& t : times) in >> t;
    for (int c = 0; c < cases; ++c) {
        int mode = 0, speed = 0;
        Layout l;
        if (!(in >> mode >> speed >> l.perimeter)) return 2;
        l.lamps = list;
        for (Lamp& u : l.lamps) u.s *= l.perimeter;
        for (double t : times) {
            LightEngine::restartClock();
            LightEngine e(l,{Mode(mode),Speed(speed)});
            e.frame(t);
            write(out,e.lamps());
        }
    }
    return out.good() ? 0 : 1;
}
constexpr int sample[] = {
#include "light_mac.inc"
};
}

int main(int count, char** arg) {
    if (count > 2) {
        std::ofstream out(arg[1],std::ios::binary);
        if (arg[2][0] == '@') return reference(out,arg[2]+1);
        for (int a = 2; a < count; ++a) {
            std::string text = arg[a];
            for (char& c : text) if (c == ',') c = ' ';
            std::istringstream in(text);
            int mode = 0, speed = 0, frames = 0, lamps = 0, ignite = 0, later = -1, off = 0;
            double perimeter = 0, fps = 0;
            if (!(in >> mode >> speed >> perimeter >> fps >> frames >> lamps >> ignite >> later >> off)) return 2;
            LightEngine light = start(garland(lamps,perimeter),{Mode(mode),Speed(speed)},ignite != 0);
            for (int f = 0; f < frames; ++f) {
                const double t = 1000+f/fps;
                if (f == frames/3 && later >= 0) light.setStyle({Mode(mode),Speed(later)},t);
                if (f == frames*2/3 && off) light.extinguish(t);
                light.frame(t);
                write(out,light.lamps());
                write(out,light.buckets());
            }
        }
        return out.good() ? 0 : 1;
    }
    std::size_t at = 0;
    float worst = 0, steady = 0; // the steady light is recalculated only five times a second
    CHECK(std::size(sample) == 8*3*20*27);
    for (Mode mode : orderedModes) for (int speed = 0; speed < 3; ++speed) {
        LightEngine light = start(garland(24,5626),{mode,Speed(speed)},true);
        for (int f = 0; f < 1480; ++f) {
            light.frame(1000+f/15.);
            if (f % 74) continue;
            for (auto values : {light.lamps(),light.buckets()}) for (float v : values) {
                float& most = mode == Mode::Steady ? steady : worst;
                most = std::max(most,std::abs(v-float(sample[at++])/10000));
            }
        }
    }
    std::printf("largest difference with the Mac code %.5f, steady %.5f\n",double(worst),double(steady));
    CHECK(worst < .0046f && steady < .0125f);
    return DONE("light_frames");
}
