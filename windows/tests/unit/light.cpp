// Rules of the light: waves, transitions, the seam of the perimeter, Windows animations off, flash limit.
#include "tests/support/test.hpp"
#include "core/light.hpp"
#include <chrono>
#include <cmath>
#include <cstdlib>
using namespace glow;

namespace {
Layout garland(int count, double perimeter, double spread = 1) {
    SplitMix r(5);
    Layout l;
    l.perimeter = perimeter;
    for (int i = 0; i < count; ++i) {
        Lamp u;
        u.s = (i+.5)/count*perimeter;
        u.family = i/5*37;
        u.j = r.next();
        u.g = 1-spread*.12*r.next();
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
double mean(std::span<const float> v) { double s = 0; for (float x : v) s += x; return s/double(v.size()); }

void waves() {
    const Layout l = garland(120,6000);
    LightEngine e(l,{Mode::Steady});
    e.ignite(50);
    e.frame(50);
    CHECK(mean(e.lamps()) == 0 && mean(e.buckets()) == 0 && !e.still(50));
    e.frame(51.4);                         // half of the perimeter is lit
    CHECK(e.lamps()[10] > .8f && e.lamps()[110] == 0);
    e.frame(53);
    CHECK(mean(e.lamps()) > .85);
    e.extinguish(60);
    CHECK(!e.still(60));
    e.frame(60.8);
    CHECK(e.lamps()[10] == 0 && e.lamps()[110] > .8f && !e.still(60.8));
    e.frame(61.6);
    CHECK(mean(e.lamps()) == 0 && mean(e.buckets()) == 0 && e.still(61.6));
    e.ignite(70);                          // on again
    e.frame(73);
    CHECK(mean(e.lamps()) > .85 && !e.still(73));
}

void transitions() {
    const Layout l = garland(120,6000);
    for (Mode from : orderedModes) for (Mode to : orderedModes) if (from != to) {
        LightEngine e(l,{from});
        e.frame(10);
        e.frame(17.3);
        const std::vector<float> before(e.lamps().begin(),e.lamps().end());
        e.setStyle({to},17.3);
        e.frame(17.3);
        for (std::size_t i = 0; i < before.size(); ++i) CHECK(std::abs(e.lamps()[i]-before[i]) < 1e-6f);
        LightEngine target(l,{from});   // never drawn before, so there is nothing to fade from
        target.setStyle({to},17.3);
        target.frame(17.3);
        e.frame(17.8); target.frame(17.8);
        for (std::size_t i = 0; i < before.size(); ++i) CHECK(std::abs(e.lamps()[i]-target.lamps()[i]) < .0085f);
    }
    // The energy saver does not touch the picture, only the frame rate.
    LightEngine e(l,{Mode::Wave});
    e.frame(1);
    const float v = e.lamps()[7];
    e.setStyle({Mode::Wave,Speed::Normal,true},1);
    e.frame(1);
    CHECK(e.lamps()[7] == v);
    CHECK(framesPerSecond({}) == 15 && framesPerSecond({Mode::Wave,Speed::Normal,true}) == 10);
}

void quiet() {
    const Layout l = garland(120,6000);
    for (Mode m : orderedModes) {
        LightEngine e(l,{m,Speed::Fast,false,true});
        e.ignite(5);
        CHECK(!e.still(5));
        e.frame(5);
        CHECK(e.still(5));
        for (std::size_t i = 0; i < l.lamps.size(); ++i) CHECK(e.lamps()[i] == float(l.lamps[i].g));
        const auto before = std::vector<float>(e.lamps().begin(),e.lamps().end());
        e.frame(1234.5);
        CHECK(std::ranges::equal(before,e.lamps()));
        e.extinguish(1300);
        CHECK(!e.still(1300));
        e.frame(1300);
        CHECK(mean(e.lamps()) == 0 && e.still(1300));
    }
    // Animations are switched on while the program runs.
    LightEngine e(l,{Mode::Chase,Speed::Normal,false,true});
    e.frame(1);
    e.setStyle({Mode::Chase},2);
    e.frame(2);
    e.frame(4);
    CHECK(!e.still(4) && mean(e.lamps()) < .9);
}

// Follows the brightest place and compares lamps on both sides of the point where the perimeter closes.
void seam() {
    for (double p : {5200.,6000.,7234.,8000.,12000.,18320.}) for (Mode m : {Mode::Chase,Mode::Wave,Mode::Festive}) {
        const int count = 400;
        const Layout l = garland(count,p,0);
        LightEngine e(l,{m});
        e.frame(0);
        double usual = 0, closing = 0;
        // Festive: only the running block, 16 to 30 seconds.
        for (double t = m == Mode::Festive ? 17 : 3; t < (m == Mode::Festive ? 29 : 63); t += 1/15.) {
            e.frame(t);
            // Averages of 8 lamps hide the random spread of the phases and the channels.
            auto part = [&](int at) { double s = 0; for (int i = 0; i < 8; ++i) s += e.lamps()[std::size_t((at+i+count)%count)]; return s/8; };
            double sum = 0;
            for (int at = 8; at+16 <= count; at += 8) sum += std::abs(part(at)-part(at+8));
            usual += sum/(count/8-2);
            closing += std::abs(part(-8)-part(0));
        }
        const double ratio = closing/usual;
        if (ratio > 1.35) std::fprintf(stderr,"perimeter %.0f, mode %d: the seam is %.2f times rougher\n",p,int(m),ratio);
        CHECK(ratio <= 1.35);
    }
}

// Most flashes in one second. A flash is a pair of opposite changes of 0.1 or more with the darker end below 0.8.
struct Flashes {
    float lo = 2, hi = -1;
    int way = 0;
    std::vector<int> hits;
    void add(float v) {
        if (hi < 0) lo = hi = v;
        lo = std::min(lo,v); hi = std::max(hi,v);
        const bool up = way <= 0 && v-lo >= .1f && lo < .8f, down = way >= 0 && hi-v >= .1f && v < .8f;
        if (up || down) { way = up ? 1 : -1; lo = hi = v; }
        hits.push_back(up || down);
    }
    double most(int second) const {
        int sum = 0, top = 0;
        for (int i = 0; i < int(hits.size()); ++i) {
            sum += hits[std::size_t(i)];
            if (i >= second) sum -= hits[std::size_t(i-second)];
            top = std::max(top,sum);
        }
        return top/2.;
    }
};

// WCAG 2.3.1: no more than three flashes in a second. Checked for one lamp, for the average of every
// 341-wide stretch of the garland (the block from the WCAG text) and for the whole screen.
void flashes() {
    const int count = 240, wide = 14;
    const Layout l = garland(count,6000);
    const char* names[] = {"steady","breathe","chase","twinkle","wave","sparks","candle","","festive"};
    std::printf("most flashes a second   one lamp  341 wide  screen\n");
    for (Mode m : orderedModes) for (Speed s : {Speed::Slow,Speed::Normal,Speed::Fast}) {
        LightEngine e(l,{m,s});
        std::vector<Flashes> lamp(count), part(count);
        Flashes all;
        const int seconds = m == Mode::Festive ? 145 : 60;
        for (int f = 0; f < seconds*15; ++f) {
            e.frame(f/15.);
            double sum = 0;
            for (int i = 0; i < wide; ++i) sum += e.lamps()[std::size_t(i)];
            for (int i = 0; i < count; ++i) {
                lamp[std::size_t(i)].add(e.lamps()[std::size_t(i)]);
                part[std::size_t(i)].add(float(sum/wide));
                sum += e.lamps()[std::size_t((i+wide)%count)]-e.lamps()[std::size_t(i)];
            }
            all.add(float(mean(e.lamps())));
        }
        double one = 0, some = 0;
        for (const auto& x : lamp) one = std::max(one,x.most(15));
        for (const auto& x : part) some = std::max(some,x.most(15));
        std::printf("%-9s speed %d       %8.1f  %8.1f  %6.1f\n",names[int(m)],int(s),one,some,all.most(15));
        CHECK(one <= 3 && some <= 3 && all.most(15) <= 3);
    }
}

void speed() {
    const Layout l = garland(900,12000);
    using Clock = std::chrono::steady_clock;
    auto ms = [](Clock::time_point a) { return std::chrono::duration<double,std::milli>(Clock::now()-a).count(); };
    for (Mode m : orderedModes) {
        auto t = Clock::now();
        LightEngine e(l,{m});
        const double prepare = ms(t);
        t = Clock::now();
        for (int i = 0; i < 300; ++i) e.frame(i/15.);
        std::printf("mode %d: prepare %.1f ms, frame %.3f ms for 900 lamps\n",int(m),prepare,ms(t)/300);
    }
}
}

int main() {
    waves();
    transitions();
    quiet();
    seam();
    flashes();
    speed();
    return DONE("light");
}
