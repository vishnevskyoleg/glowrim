// How often the snow is drawn and how it is sent.
#include "tests/support/test.hpp"
#include "core/pace.hpp"
#include <initializer_list>
#include <utility>
using namespace glow;
namespace {
// The computer: snow and lights cost so much, the lights are drawn 15 times a second as in App::draw.
struct Run {
    SnowPace pace;
    double snow;
    double t = 0;
    int changes = 0, slowest = 30;
    double top = 0; // seconds at 30
    explicit Run(double cost) : snow(cost) {}
    void go(double length, double load = 0, bool eco = false) {
        for (const double end = t+length; t < end;) {
            const int rate = pace.rate(eco);
            if (!eco) pace.spent(snow+load);
            t += 1./rate;
            if (rate == 30) top += 1./rate;
            slowest = std::min(slowest,rate);
            changes += pace.rate(eco) != rate;
        }
    }
    int rate() const { return pace.rate(false); }
    void count() { changes = 0; top = 0; slowest = 30; }
};
}
static void steady() {
    Run quick(.0015);
    CHECK(quick.rate() == 30 && quick.pace.rate(true) == 10);
    quick.go(600);
    CHECK(quick.changes == 0);                     // 4.5% of a core
    Run middle(.005);
    middle.go(600);
    CHECK(middle.rate() == 20 && middle.changes == 1); // 15% at 30, 10% at 20. No jumping
    Run slow(.02);
    slow.go(600);
    CHECK(slow.rate() == 15 && slow.changes == 2);
    SnowPace odd;
    odd.spent(-1);
    odd.spent(0./1.);
    CHECK(odd.rate(false) == 30);
}
// The bug of a61cdca: after one busy second the snow stayed at 15 or 20 for good.
static void shortLoad() {
    for (double cost : {.0002,.0005,.001,.0022,.003,.0035}) for (double load : {.003,.015,.1}) for (double length : {.5,1.,5.}) {
        Run run(cost);
        run.go(30);
        CHECK(run.changes == 0);
        run.go(length,load);
        run.go(12);
        CHECK(run.rate() == 30);
        run.count();
        run.go(600);
        CHECK(run.changes == 0);
    }
}
static void longLoad() {
    Run run(.001);
    run.go(5);
    run.count();
    run.go(1800,.015);
    CHECK(run.rate() == 15 && run.changes == 2);   // down twice, no tries while it is busy
    run.go(12);
    CHECK(run.rate() == 30);
    // A load that comes and goes every few seconds must not pull the snow up and down with it.
    for (double period : {1.,3.,5.,8.,15.,25.}) {
        Run waves(.001);
        for (int k = 0; k < 60; ++k) { waves.go(period,.015); waves.go(period); }
        waves.count();
        const double began = waves.t;
        while (waves.t < began+600) { waves.go(period,.015); waves.go(period); }
        if (waves.changes > 24) std::printf("load every %.0f s: %d changes in 10 minutes\n",period,waves.changes);
        CHECK(waves.changes <= 24);                // a try or none in a minute
        waves.go(130);                             // the longest wait for each of the two steps
        CHECK(waves.rate() == 30);
    }
}
// Finding P4 of 55c5b05: a cost between the two limits runs at 30 from a calm start, but after a load it stayed at 20.
static void nearTheLimit() {
    for (auto [cost,rate] : {std::pair{.0037,30},{.0038,30},{.0039,30},{.00399,30},{.0056,20},{.0058,20},{.0059,20}}) {
        Run run(cost);
        run.go(120);
        CHECK(run.rate() == rate);
        for (double length : {1.,20.}) {
            run.go(length,.015);
            CHECK(run.rate() == 15);
            run.go(30);
            CHECK(run.rate() == rate);
            run.count();
            run.go(600);
            CHECK(run.changes == 0);
        }
    }
    for (double cost : {.00405,.0045,.0061,.02}) {  // too much for the faster rate: not even a try
        Run run(cost);
        run.go(60);
        run.count();
        run.go(1800);
        CHECK(run.changes == 0 && run.rate() < 30);
    }
    // The cost sways over the limit. Tries become rare, the snow does not go up and down with it. Below the lower
    // limit (3.6 ms) the faster rate is right in every calm phase, there the snow may follow a slow load.
    for (double low : {.0036,.0037,.0038,.0039}) for (double period : {2.,7.,20.,45.}) {
        Run sway(low);
        const auto swing = [&](double length) {
            for (const double end = sway.t+length; sway.t < end;) { sway.go(period,.00045); sway.go(period); }
        };
        swing(1800);
        sway.count();
        swing(600);
        const int allowed = low < .00366 ? 24 : 4;
        if (sway.changes > allowed) std::printf("%.1f ms, swing %.0f s: %d changes in 10 minutes\n",low*1000,period,sway.changes);
        CHECK(sway.changes <= allowed);
    }
    Run busy(.0038);                               // a try never outlives a real load
    busy.go(60);
    busy.go(1,.015);
    busy.go(600,.004);
    CHECK(busy.rate() < 30);
}
static void powerAndSleep() {
    Run run(.0005);
    run.go(60);
    run.go(60,.004,true);                          // battery: other work, nothing is learned from it
    CHECK(run.rate() == 30 && run.pace.rate(true) == 10);
    run.go(1,.015);                                // busy, then the plug is pulled out
    CHECK(run.rate() < 30);
    run.go(60,0,true);
    run.go(12);
    CHECK(run.rate() == 30);
    for (double cost : {.001,.003,.0035}) {
        Run sleeper(cost);
        for (int night = 0; night < 20; ++night) { sleeper.go(3); sleeper.pace.spent(8*3600); }
        CHECK(sleeper.changes == 0 && sleeper.rate() == 30); // one frame that lasted all night
    }
}
static void sending() {
    const auto decide = [](double whole, double parts, double noise = 0) {
        SendChoice c;
        int n = 0, cut = 0;
        while (!c.decided()) {
            cut += c.parts();
            c.took((c.parts() ? parts : whole)+(n%5 == 0 ? noise : 0));
            ++n;
        }
        CHECK(n == 2*SendChoice::tries && cut == SendChoice::tries);
        const bool answer = c.parts();
        c.took(9);
        CHECK(c.parts() == answer);
        return answer;
    };
    CHECK(decide(.004,.001) && decide(.004,.001,.05));
    CHECK(!decide(.001,.004) && !decide(.001,.001) && !decide(.001,.0009)); // no clear gain: the simple way
    for (int frames : {0,1,7,24}) { // Windows refuses a part: whole for good
        SendChoice c;
        for (int k = 0; k < frames; ++k) c.took(c.parts() ? .001 : .004);
        c.refused();
        c.took(.001);
        CHECK(c.decided() && !c.parts());
    }
}
int main() {
    steady();
    shortLoad();
    longLoad();
    nearTheLimit();
    powerAndSleep();
    sending();
    return DONE("pace");
}
