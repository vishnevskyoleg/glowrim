#include "tests/support/test.hpp"
#include "core/displays.hpp"
#include <map>
using namespace glow;
using Screens = std::vector<ScreenSpec>;

namespace {
enum class Bar { Bottom, Top, Left, Right, Hidden };
ScreenSpec display(int n, Rect bounds, double scale, bool primary, Bar bar = Bar::Bottom) {
    const int t = int(48*scale);
    Rect work = bounds;
    if (bar == Bar::Bottom || bar == Bar::Top) work.h -= t;
    if (bar == Bar::Left || bar == Bar::Right) work.w -= t;
    if (bar == Bar::Top) work.y += t;
    if (bar == Bar::Left) work.x += t;
    return {bounds,work,scale,0,primary,L"\\\\.\\DISPLAY"+std::to_wstring(n)};
}
Screens chosen(Screens all, bool every = true) {
    Settings s;
    s.displays = every ? DisplayMode::All : DisplayMode::Main;
    number(all);
    return chooseScreens(std::move(all),s);
}

// The windows of all displays: on their own display, off the taskbar, never one over another.
void checkWindows(const Screens& screens, unsigned edges = EdgeAll) {
    std::vector<Rect> all;
    for (const auto& s : screens) {
        Look look;
        look.edges = edges;
        const Layout l = layout(s,look);
        std::vector<Rect> mine;
        for (const auto& p : l.panels) {
            const Rect r{p.rect.x+s.bounds.x,p.rect.y+s.bounds.y,p.rect.w,p.rect.h};
            CHECK(!r.empty() && intersect(r,s.work) == r);
            mine.push_back(r);
        }
        // Around the whole frame every pixel has its window: no holes at corners and joints.
        const Rect w = s.work;
        const Rect sides[] = {{w.x,w.y,w.w,1},{w.right()-1,w.y,1,w.h},{w.x,w.bottom()-1,w.w,1},{w.x,w.y,1,w.h}};
        for (int e = 0; e < 4; ++e) if (edges == EdgeAll) {
            int covered = 0;
            for (Rect r : mine) { const Rect c = intersect(r,sides[e]); covered += c.w*c.h; }
            CHECK(covered == sides[e].w*sides[e].h);
        }
        all.insert(all.end(),mine.begin(),mine.end());
    }
    for (std::size_t i = 0; i < all.size(); ++i) for (std::size_t j = 0; j < i; ++j) CHECK(intersect(all[i],all[j]).empty());
}
// Applies the change the way App::rebuild does. Returns how many displays were built again.
struct Windows {
    std::map<std::wstring,int> built;
    Screens now;
    int go(const Screens& next) {
        const ScreenChange d = compare(now,next);
        CHECK(d.keep.size()+d.remove.size() == now.size() && d.keep.size()+d.add.size() == next.size());
        Screens after(next.size());
        for (auto [a,b] : d.keep) { 
            // Only the name and the main flag may differ: they are not in the picture.
            ScreenSpec old = now[std::size_t(a)];
            old.name = next[std::size_t(b)].name;
            old.primary = next[std::size_t(b)].primary;
            CHECK(old == next[std::size_t(b)]);
            after[std::size_t(b)] = old;
        }
        for (int i : d.add) after[std::size_t(i)] = next[std::size_t(i)];
        CHECK(after == next); // nothing old is left, nothing is missing
        now = next;
        return int(d.add.size());
    }
};
const Rect fullHd{0,0,1920,1080}, uhd{0,0,3840,2160};
Rect at(Rect r, int x, int y) { r.x = x; r.y = y; return r; }
}

int main() {
    // The table from the plan: sizes, scales, taskbar on each side, a second display on each side.
    int layouts = 0;
    for (Rect size : {fullHd,Rect{0,0,2560,1440},uhd,Rect{0,0,1080,1920},Rect{0,0,1366,768}})
        for (double scale : {1.,1.25,1.5,2.})
            for (Bar bar : {Bar::Bottom,Bar::Top,Bar::Left,Bar::Right,Bar::Hidden}) {
                checkWindows(chosen({display(1,size,scale,true,bar)}));
                ++layouts;
                for (Rect second : {at(uhd,size.w,0),at(uhd,-3840,-300),at(uhd,200,-2160),at(uhd,-500,size.h),
                                    Rect{size.w,-700,1440,2560}}) {
                    checkWindows(chosen({display(1,size,scale,true,bar),display(2,second,3-scale,false,bar)}));
                    ++layouts;
                }
            }
    for (unsigned edges = 1; edges < 16; ++edges) checkWindows(chosen({display(1,fullHd,1,true)}),edges);
    CHECK(layouts == 600);

    // The number of a display does not depend on the order of the list.
    const ScreenSpec a = display(1,fullHd,1,true), b = display(2,at(uhd,1920,0),2,false);
    CHECK(chosen({a,b}) == chosen({b,a}));
    CHECK(chosen({a,b})[1].index == 1);
    {
        Screens odd{a,a,b,a};
        odd[0].device = L"WinDisc"; odd[1].device = L""; odd[3].device = L"\\\\.\\DISPLAY99999999999";
        number(odd);
        CHECK(odd[0].index == 0 && odd[1].index == 2 && odd[2].index == 1 && odd[3].index == 3);
    }

    // Main display only.
    CHECK(chosen({b,a},false) == Screens{chosen({a})});
    { ScreenSpec c = a; c.primary = false; CHECK(chosen({b,c},false).size() == 1); }
    CHECK(chosen({},false).empty() && chosen({},true).empty());

    // Broken data for a moment: an old work area, a tiny, empty or mirrored display.
    {
        ScreenSpec c = b;
        c.work = {0,0,1920,1032};
        CHECK(chosen({c})[0].work == c.bounds);
        c.work = {1900,-50,9000,9000};
        CHECK(chosen({c})[0].work == c.bounds);
        CHECK(chosen({display(3,{0,0,200,100},1,false),display(4,{},1,false)}).empty());
        ScreenSpec mirror = display(3,fullHd,1,false);
        CHECK(chosen({mirror,a}).size() == 1 && chosen({mirror,a})[0].primary);
        CHECK(chosen({a,mirror}) == chosen({a}));
    }

    // One day of a person with two displays. Only what changed is built again.
    Windows w;
    CHECK(w.go(chosen({a,b})) == 2);
    CHECK(w.go(chosen({b,a})) == 0);
    CHECK(w.go(chosen({display(1,fullHd,1,true,Bar::Hidden),b})) == 1);           // the taskbar hides itself
    CHECK(w.go(chosen({a,b})) == 1);
    CHECK(w.go(chosen({a,display(2,at(uhd,1920,0),1.5,false)})) == 1);            // scale
    CHECK(w.go(chosen({a,display(2,{1920,0,2160,3840},2,false)})) == 1);          // turned
    CHECK(w.go(chosen({a,b})) == 1);
    CHECK(w.go(chosen({a})) == 0 && w.now.size() == 1);                           // unplugged
    CHECK(w.go(chosen({a,b})) == 1);                                              // back
    CHECK(w.go(chosen({display(1,at(fullHd,-1920,0),1,false),display(2,uhd,2,true)})) == 2); // the other is main now
    CHECK(w.go(chosen({display(1,at(fullHd,-1920,0),1,false),display(2,uhd,2,true)},false)) == 0 && w.now[0].index == 1);
    CHECK(w.go({}) == 0 && w.now.empty());                                        // no display at all
    CHECK(w.go(chosen({b})) == 1);                                                // the first one stays off
    CHECK(w.go(chosen({a,b})) == 1);

    // Names for the settings file: the monitor and its socket, nothing that breaks the file.
    {
        const std::string id = screenId(L"\\\\?\\DISPLAY#GSM5B08#5&1ca4a7f3&0&UID4352#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}");
        CHECK(id.find("GSM5B08") != std::string::npos && id.find("UID4352") != std::string::npos);
        CHECK(id.find_first_of("\\\"|") == std::string::npos);
        CHECK(id != screenId(L"\\\\?\\DISPLAY#GSM5B08#5&1ca4a7f3&0&UID4353#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}"));
        Settings s;
        s.displays = DisplayMode::Chosen;
        s.displaysOff = {id};
        s.sign = Sign::Wire;
        CHECK(validate(s) == s);
    }

    // The choice of single displays.
    {
        ScreenSpec one = a, two = b, three = display(3,at(fullHd,-1920,0),1,false);
        one.id = "one"; two.id = "two"; three.id = "three";
        Screens some{one,two,three};
        number(some);
        const Screens all = tidyScreens(some);
        const auto lit = [&](const Settings& s) {
            std::string out;
            for (const auto& c : chooseScreens(all,s)) { CHECK(screenLit(s,all,c.id)); out += c.id+(c.sign ? "* " : " "); }
            return out;
        };
        Settings s;
        CHECK(lit(s) == "one two three ");
        s.sign = Sign::Neon;
        CHECK(lit(s) == "one* two three ");
        s.displays = DisplayMode::Main;
        CHECK(lit(s) == "one* ");
        s = switchScreen(s,all,"two",true); // from "main only" the third one stays dark
        CHECK(s.displays == DisplayMode::Chosen && lit(s) == "one* two ");
        s = switchScreen(s,all,"one",false);
        CHECK(lit(s) == "two* " && !screenLit(s,all,"one"));
        s.edges = EdgeBottom;
        CHECK(lit(s) == "two "); // no top branch, no sign
        s = switchScreen(s,all,"two",false);
        CHECK(lit(s).empty());
        // A new monitor is lit, and an unplugged one is remembered.
        ScreenSpec four = display(4,at(fullHd,0,-1080),1,false);
        four.id = "four";
        CHECK(chooseScreens({two,four},s).size() == 1 && chooseScreens({two,four},s)[0].id == "four");
        s = switchScreen(s,Screens{two,four},"two",true);
        CHECK(lit(s) == "two ");
        s = switchScreen(s,all,"nobody",true);
        CHECK(lit(s) == "two ");
        // The sign moves to another display: both are built again, others stay.
        Settings from, to;
        from.sign = to.sign = Sign::Marquee;
        to = switchScreen(to,all,"one",false);
        const auto d = compare(chooseScreens(all,from),chooseScreens(all,to));
        CHECK(d.remove.size() == 2 && d.add.size() == 1 && d.keep.size() == 1);
        // Two monitors without a serial number behind one adapter.
        two.id = "one";
        const Screens same = tidyScreens({one,two});
        CHECK(same.size() == 2 && same[0].id != same[1].id);

        // Names in the window.
        Screens named{one,b,three};
        named[0].name = named[1].name = L"DELL U2720Q";
        named[2].builtin = true;
        const auto t = screenTitles(named,true);
        CHECK(t[0] == L"DELL U2720Q (1)" && t[1] == L"DELL U2720Q (2)" && t[2] == L"Встроенный экран");
        CHECK(screenTitles(Screens{three},false)[0] == L"Display" && screenTitles({},true).empty());
    }

    // A burst ends 0.3 s after its last message, an endless one is cut after 2 s.
    SettleWait s;
    CHECK(s.event(10) == .3 && s.event(10.2) == .3 && s.event(11.6) == .3);
    CHECK(s.event(11.9) < .11 && s.event(11.9) > .09 && s.event(20) == .01);
    s.done();
    CHECK(s.event(20) == .3);
    return DONE("displays");
}
