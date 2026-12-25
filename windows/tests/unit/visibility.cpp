#include "tests/support/test.hpp"
#include "core/visibility.hpp"
#include <cmath>
#include <ctime>
using namespace glow;

using Flags = std::vector<int>;
static Flags flags(const std::vector<bool>& v) { return Flags(v.begin(),v.end()); }
struct Screen { Rect bounds, work; };

static void fullScreenTable() {
    const Screen one{{0,0,1920,1080},{0,0,1920,1032}};
    const Screen second{{1920,0,3840,2160},{1920,0,3840,2160}};    // 4K, no taskbar on it
    const Screen left{{-1080,-400,1080,1920},{-1080,-400,1080,1872}};    // turned, negative coordinates
    const Screen hiding{{0,0,1920,1080},{0,0,1920,1080}};          // taskbar set to auto-hide

    const WindowInfo desktop{.frame={-1080,-400,6840,2560},.desktop=true};
    const WindowInfo taskbar{.frame={0,1032,1920,48},.shell=true,.topmost=true,.tool=true};
    const WindowInfo small{.frame={300,200,800,600},.caption=true};
    const WindowInfo smallActive{.frame={300,200,800,600},.foreground=true,.caption=true};
    const WindowInfo browser{.frame={0,0,1920,1080},.foreground=true};               // F11
    const WindowInfo browserBehind{.frame={0,0,1920,1080}};
    const WindowInfo maximized{.frame={-8,-8,1936,1048},.foreground=true,.maximized=true,.caption=true};
    const WindowInfo maximizedAutoHide{.frame={-8,-8,1936,1096},.foreground=true,.maximized=true,.caption=true};
    const WindowInfo overlay{.frame={0,0,1920,1080},.topmost=true,.tool=true,.layered=true,.clickThrough=true};
    const WindowInfo recorder{.frame={0,0,1920,1080},.topmost=true,.layered=true};
    const WindowInfo start{.frame={0,0,1920,1080},.foreground=true,.shell=true,.topmost=true};
    const WindowInfo dialog{.frame={600,300,700,400},.foreground=true,.caption=true,.owned=true};
    const WindowInfo pinned{.frame={1500,700,400,300},.caption=true,.topmost=true};
    const WindowInfo film{.frame={1920,0,3840,2160},.topmost=true};

    struct Case { const char* name; std::vector<Screen> screens; std::vector<WindowInfo> windows; Flags full; };
    const Case cases[] = {
        {"empty desktop",{one},{taskbar,desktop},{0}},
        {"no windows at all, Explorer restarts",{one},{},{0}},
        {"ordinary window",{one},{taskbar,smallActive,desktop},{0}},
        {"F11 browser",{one},{browser,taskbar,desktop},{1}},
        {"F11 with the taskbar still above",{one},{taskbar,browser,desktop},{1}},
        {"maximized",{one},{taskbar,maximized,desktop},{0}},
        {"maximized, taskbar auto-hides",{hiding},{taskbar,maximizedAutoHide,desktop},{0}},
        {"F11, taskbar auto-hides",{hiding},{browser,desktop},{1}},
        {"F11 keeps the maximized flag",{hiding},{{.frame={0,0,1920,1080},.foreground=true,.maximized=true},desktop},{1}},
        {"store app keeps its frame",{one},{{.frame={0,0,1920,1080},.foreground=true,.maximized=true,.caption=true},desktop},{1}},
        {"game a pixel larger",{one},{{.frame={0,0,1920,1081},.foreground=true},desktop},{1}},
        {"game a pixel smaller",{one},{{.frame={0,0,1920,1079},.foreground=true},desktop},{1}},
        {"window as large as the work area",{one},{{.frame={0,0,1920,1032},.foreground=true},desktop},{0}},
        {"Alt+Tab to a small window",{one},{smallActive,browserBehind,desktop},{0}},
        {"Alt+Tab back",{one},{browser,small,desktop},{1}},
        {"dialog of the full-screen program",{one},{dialog,browserBehind,desktop},{1}},
        {"pinned window over a film",{one},{pinned,browser,desktop},{1}},
        {"pinned window on the desktop",{one},{pinned,desktop},{0}},
        {"click-through overlay",{one},{overlay,smallActive,desktop},{0}},
        {"click-through overlay over a game",{one},{overlay,browser,desktop},{1}},
        {"inactive recorder overlay",{one},{recorder,smallActive,desktop},{0}},
        {"Start menu over an ordinary window",{one},{start,small,desktop},{0}},
        {"Start menu over a film",{one},{start,browserBehind,desktop},{1}},
        {"helper window of one pixel over a film",{one},{{.frame={0,0,1,1}},browser,desktop},{1}},
        {"Win+D over a film",{one},{taskbar,desktop,browserBehind},{0}},
        {"tiny WorkerW above a film",{one},{{.frame={0,0,0,0},.desktop=true},browser,desktop},{1}},
        {"two screens, film on the second, work on the first",{one,second},{film,smallActive,desktop},{0,1}},
        {"two screens, F11 on the first",{one,second},{browser,desktop},{1,0}},
        {"both screens full",{one,second},{browser,film,desktop},{1,1}},
        {"one game over both screens",{one,{{1920,0,1920,1080},{1920,0,1920,1080}}},
            {{.frame={0,0,3840,1080},.foreground=true},desktop},{1,1}},
        {"maximized window hangs over the next screen",{one,second},{maximized,film,desktop},{0,1}},
        {"window across two screens belongs to the larger part",{one,second},
            {{.frame={1700,100,1300,800},.foreground=true,.caption=true},browserBehind,desktop},{1,0}},
        {"negative coordinates",{one,left},{{.frame={-1080,-400,1080,1920}},smallActive,desktop},{0,1}},
        {"no screens",{},{browser},{}},
    };
    for (const auto& c : cases) {
        std::vector<Rect> bounds, work;
        for (const auto& s : c.screens) { bounds.push_back(s.bounds); work.push_back(s.work); }
        if (flags(fullScreens(bounds,work,c.windows)) != c.full) { std::fprintf(stderr,"full screen: %s\n",c.name); ++failures; }
    }
    CHECK(isDesktopClass(L"Progman") && isDesktopClass(L"WorkerW") && !isDesktopClass(L"Chrome_WidgetWin_1"));
    CHECK(isShellClass(L"Shell_TrayWnd") && isShellClass(L"XamlExplorerHostIslandWindow") && !isShellClass(L"CabinetWClass"));
}

static SystemState twoScreens() {
    SystemState s;
    s.now = 1'800'000'000;
    s.screens = {{0,0,1920,1080},{1920,0,1920,1080}};
    s.work = {{0,0,1920,1032},{1920,0,1920,1080}};
    return s;
}
static WindowInfo filmOn(int screen) {
    WindowInfo w;
    w.frame = {screen*1920,0,1920,1080};
    return w;
}

static void decisionTable() {
    struct Case {
        const char* name;
        void (*change)(Settings&, SystemState&);
        Flags visible;
        Reason reason;
        int recheck = 0;
        bool wake = false;
    };
    const Case cases[] = {
        {"usual",[](Settings&, SystemState&) {},{1,1},Reason::None,2000},
        {"switched off",[](Settings& s, SystemState&) { s.enabled = false; },{0,0},Reason::Off},
        {"off beats a pause",[](Settings& s, SystemState& st) { s.enabled = false; s.hiddenUntil = st.now+60; },{0,0},Reason::Off},
        {"pause",[](Settings& s, SystemState& st) { s.hiddenUntil = st.now+60; },{0,0},Reason::Paused,0,true},
        {"pause ends this second",[](Settings& s, SystemState& st) { s.hiddenUntil = st.now; },{1,1},Reason::None,2000},
        {"locked during a pause",[](Settings& s, SystemState& st) { s.hiddenUntil = st.now+60; st.locked = true; },{0,0},Reason::Paused},
        {"locked",[](Settings&, SystemState& st) { st.locked = true; },{0,0},Reason::Locked},
        {"display off",[](Settings&, SystemState& st) { st.displayOff = true; },{0,0},Reason::DisplayOff},
        {"asleep",[](Settings&, SystemState& st) { st.asleep = st.displayOff = true; },{0,0},Reason::Asleep},
        {"woke up at the lock screen",[](Settings&, SystemState& st) { st.locked = true; },{0,0},Reason::Locked},
        {"film on the second display",[](Settings&, SystemState& st) { st.windows = {filmOn(1)}; },{1,0},Reason::None,2000},
        {"films on both",[](Settings&, SystemState& st) { st.windows = {filmOn(0),filmOn(1)}; },{0,0},Reason::FullScreen,5000},
        {"films on both, option off",[](Settings& s, SystemState& st) { s.hideInFullScreen = false; st.windows = {filmOn(0),filmOn(1)}; },
            {1,1},Reason::None,2000}, // still looks for a maximized window under the top branch
        {"films on both, option off, no top branch",[](Settings& s, SystemState& st) {
            s.hideInFullScreen = false; s.edges = EdgeBottom; st.windows = {filmOn(0),filmOn(1)}; },{1,1},Reason::None},
        {"remote desktop",[](Settings&, SystemState& st) { st.remote = true; },{1,1},Reason::None,2000},
        {"a call program in front",[](Settings&, SystemState& st) { st.callInFront = true; },{0,0},Reason::Call},
        {"locked during a call",[](Settings&, SystemState& st) { st.callInFront = st.locked = true; },{0,0},Reason::Locked},
        {"no displays",[](Settings&, SystemState& st) { st.screens.clear(); },{},Reason::None},
    };
    for (const auto& c : cases) {
        Settings s;
        SystemState st = twoScreens();
        c.change(s,st);
        const Decision d = decide(s,st);
        if (flags(d.visible) != c.visible || d.reason != c.reason || d.recheck != c.recheck || (d.wakeAt != 0) != c.wake) {
            std::fprintf(stderr,"decision: %s\n",c.name);
            ++failures;
        }
    }
    // Every combination: nothing visible has a reason, and an absent person means no timers.
    for (int bits = 0; bits < 512; ++bits) {
        const auto bit = [bits](int i) { return (bits >> i & 1) != 0; };
        Settings s;
        SystemState st = twoScreens();
        s.enabled = bit(0);
        s.hiddenUntil = bit(1) ? st.now+60 : 0;
        s.hideInFullScreen = bit(2);
        st.locked = bit(3); st.displayOff = bit(4); st.asleep = bit(5); st.remote = bit(6);
        if (bit(7)) st.windows.push_back(filmOn(0));
        if (bit(8)) st.windows.push_back(filmOn(1));
        const Decision d = decide(s,st);
        const bool any = d.visible[0] || d.visible[1];
        CHECK(any == (d.reason == Reason::None));
        CHECK(!(st.locked || st.displayOff || st.asleep || !s.enabled) || (!any && !d.recheck && !d.wakeAt));
    }
    Settings s;
    SystemState st = twoScreens();
    CHECK(!decide(s,st).eco && !decide(s,st).reduceMotion);
    st.onBattery = true;
    CHECK(decide(s,st).eco);
    st.onBattery = false; st.energySaver = true;
    CHECK(decide(s,st).eco);
    st.animations = false;
    CHECK(decide(s,st).reduceMotion);
    st.animations = st.remote = true;
    CHECK(decide(s,st).reduceMotion);
}

static void battery() {
    struct Case { const char* name; void (*change)(Settings&, SystemState&); bool eco, low; };
    const Case cases[] = {
        {"desktop PC",[](Settings&, SystemState&) {},false,false},
        {"charger, 5%",[](Settings&, SystemState& st) { st.batteryPercent = 5; },false,false},
        {"battery, 20%",[](Settings&, SystemState& st) { st.onBattery = true; st.batteryPercent = 20; },true,false},
        {"battery, 19%",[](Settings&, SystemState& st) { st.onBattery = true; st.batteryPercent = 19; },true,true},
        {"battery, 0%",[](Settings&, SystemState& st) { st.onBattery = true; st.batteryPercent = 0; },true,true},
        {"battery, charge unknown",[](Settings&, SystemState& st) { st.onBattery = true; },true,false},
        {"energy saver with a charger",[](Settings&, SystemState& st) { st.energySaver = true; st.batteryPercent = 10; },true,false},
        {"19%, switched off",[](Settings& s, SystemState& st) { s.enabled = false; st.onBattery = true; st.batteryPercent = 19; },true,false},
        {"19%, locked",[](Settings&, SystemState& st) { st.locked = st.onBattery = true; st.batteryPercent = 19; },true,false},
        {"19%, a call",[](Settings&, SystemState& st) { st.callInFront = st.onBattery = true; st.batteryPercent = 19; },true,false},
        {"19%, film on both displays",[](Settings&, SystemState& st) {
            st.onBattery = true; st.batteryPercent = 19; st.windows = {filmOn(0),filmOn(1)}; },true,false},
        {"19%, film on one display",[](Settings&, SystemState& st) {
            st.onBattery = true; st.batteryPercent = 19; st.windows = {filmOn(0)}; },true,true},
    };
    for (const auto& c : cases) {
        Settings s;
        SystemState st = twoScreens();
        c.change(s,st);
        const Decision d = decide(s,st);
        if (d.eco != c.eco || d.lowBattery != c.low) { std::fprintf(stderr,"battery: %s\n",c.name); ++failures; }
        CHECK(offerCalm(d,Mode::Twinkle,false) == c.low && !offerCalm(d,Mode::Twinkle,true));
        CHECK(!offerCalm(d,Mode::Steady,false) && !offerCalm(d,Mode::Breathe,false));
    }
}

static std::int64_t local(int y, int m, int d, int h, int min) {
    std::tm t{};
    t.tm_year = y-1900; t.tm_mon = m-1; t.tm_mday = d; t.tm_hour = h; t.tm_min = min; t.tm_isdst = -1;
    return std::int64_t(std::mktime(&t));
}
static void morning() {
    CHECK(nextMorning(local(2026,12,25,23,30)) == local(2026,12,26,9,0));
    CHECK(nextMorning(local(2026,12,26,2,0)) == local(2026,12,26,9,0));
    CHECK(nextMorning(local(2026,12,26,9,0)) == local(2026,12,27,9,0));
    CHECK(nextMorning(local(2026,12,31,22,0)) == local(2027,1,1,9,0));
    // Every hour of a year with its clock changes: always 9:00, never more than 25 hours ahead.
    const std::int64_t start = local(2027,1,1,0,30);
    for (std::int64_t t = start; t < start+366*86400; t += 3600) {
        const std::int64_t at = nextMorning(t);
        CHECK(at > t && at-t <= 25*3600);
        const std::time_t raw = std::time_t(at);
        std::tm tm{};
#ifdef _WIN32
        localtime_s(&tm,&raw);
#else
        localtime_r(&raw,&tm);
#endif
        CHECK(tm.tm_hour == 9 && tm.tm_min == 0);
    }
    CHECK(nextMorning(0,0) == 9*3600 && nextMorning(9*3600,0) == 33*3600);
    CHECK(nextMorning(0,4*3600) == 5*3600);
}

static void fades() {
    Fade f;
    CHECK(f.at(0) == 0 && f.done(0));
    f.set(1,10);
    CHECK(f.at(10) == 0 && !f.done(10.1) && std::abs(f.at(10.125)-.5) < 1e-9 && f.at(10.25) == 1 && f.done(10.25));
    f.set(0,12);
    const double half = f.at(12.125);
    f.set(1,12.125); // changed its mind on the way
    CHECK(std::abs(f.at(12.125)-half) < 1e-9 && f.done(12.26) && f.at(12.26) == 1);
    f.set(1,13);
    CHECK(f.done(13) && f.at(13) == 1);
    f.set(0,14,0);
    CHECK(f.done(14) && f.at(14) == 0);
    f.set(1,20);
    double last = 0;
    for (int i = 0; i <= 30; ++i) { const double v = f.at(20+i*.01); CHECK(v >= last && v <= 1); last = v; }
}

int main() {
    fullScreenTable(); decisionTable(); battery(); morning(); fades();
    return DONE("visibility");
}
