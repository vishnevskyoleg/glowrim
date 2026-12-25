#include "tests/support/test.hpp"
#include "core/displays.hpp"
#include "core/sign.hpp"
#include "core/visibility.hpp"
#include <cmath>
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
Screens chosen(Screens all) { number(all); return tidyScreens(std::move(all)); }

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
            // Only the main flag may differ: it is not in the picture.
            ScreenSpec old = now[std::size_t(a)];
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

    // Every display is lit, whichever is the main one, and a new one too.
    {
        ScreenSpec c = a, d = display(3,at(fullHd,-1920,0),1,false);
        c.primary = false;
        CHECK(chosen({b,a}).size() == 2 && chosen({b,c}).size() == 2 && chosen({b,a,d}).size() == 3 && chosen({}).empty());
    }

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
    CHECK(w.go(chosen({display(1,at(fullHd,-1920,0),1,true),display(2,uhd,2,false)})) == 0 && w.now.size() == 2);
    CHECK(w.go({}) == 0 && w.now.empty());                                        // no display at all
    CHECK(w.go(chosen({b})) == 1);                                                // comes back alone
    CHECK(w.go(chosen({a,b})) == 1);

    // One garland for displays of different sizes: every choice of the person is seen on each of them.
    {
        const Screens three = chosen({a,b,display(3,Rect{-1440,-700,1440,2560},1.25,false)});
        CHECK(three.size() == 3);
        for (const auto& s : three) {
            const Look usual;
            const Layout plan = layout(s,usual);
            Look other = usual;
            other.model = Model::Fir;
            CHECK(layout(s,other).placements[0].piece != plan.placements[0].piece);
            other = usual;
            other.thickness = Thickness::Lush;
            CHECK(layout(s,other).depth > plan.depth);
            other = usual;
            other.edges = EdgeBottom;
            CHECK(layout(s,other).panels.size() < plan.panels.size());
            for (Sign style : {Sign::Marquee,Sign::Neon,Sign::Wire}) {
                other = usual;
                other.sign = signResource(style,true);
                CHECK(!signRect(plan,s,other).empty());
                other.edges = EdgeBottom;
                CHECK(signRect(layout(s,other),s,other).empty());
            }
            CHECK(signRect(plan,s,usual).empty());
            // The same proportion everywhere: the depth follows the short side.
            const double share = double(plan.depth)/std::min(s.bounds.w,s.bounds.h);
            const Layout first = layout(three[0],usual);
            CHECK(std::abs(share-double(first.depth)/std::min(three[0].bounds.w,three[0].bounds.h)) < .004);
        }
    }

    // The stand-in displays of the tests: whole, side by side, and only the new one is built.
    for (Rect size : {fullHd,uhd,Rect{0,0,1366,768},Rect{-1280,40,1280,1024}}) {
        const ScreenSpec real = display(1,size,1.5,true);
        std::int64_t area = 0;
        const Screens parts = standIns(real,3);
        for (const auto& p : parts) {
            CHECK(p.work == p.bounds && p.scale == 1.5 && intersect(p.bounds,size) == p.bounds);
            area += std::int64_t(p.bounds.w)*p.bounds.h;
        }
        CHECK(area == std::int64_t(size.w)*size.h);
        checkWindows(tidyScreens(parts));
        Windows cut;
        CHECK(cut.go(chosen({real})) == 1 && cut.go(chosen(standIns(real,1))) == 1);
        CHECK(cut.go(chosen(standIns(real,2))) == 1 && cut.go(chosen(standIns(real,3))) == 1 && cut.now.size() == 3);
        CHECK(cut.go(chosen(standIns(real,2))) == 0 && cut.now.size() == 2 && cut.go(chosen({real})) == 1);
    }
    {
        const Screens parts = standIns(display(1,fullHd,1,true),3);
        CHECK(parts[0].bounds == (Rect{0,0,1200,1080}) && parts[1].bounds == (Rect{1200,0,720,600}) && parts[2].bounds == (Rect{1200,600,720,480}));
        CHECK(parts[0].primary && !parts[1].primary && standIns(parts[0],0).empty() && standIns(parts[0],9).size() == 3);
        const Screens big = standIns(parts[0],4);
        CHECK(big.size() == 1 && big[0].bounds.w == 3840 && big[0].scale == 2 && big[0].primary);
        // Full screen on one of them hides only that one.
        SystemState st;
        for (const auto& p : parts) { st.screens.push_back(p.bounds); st.work.push_back(p.work); }
        WindowInfo film;
        film.frame = parts[1].bounds;
        film.foreground = true;
        st.windows = {film};
        CHECK((decide({},st).visible == std::vector<bool>{true,false,true}));
    }

    // The settings open on the display with the pointer, also when it is next to an edge.
    for (const auto& [here,next] : {std::pair{fullHd,at(uhd,1920,0)},{at(fullHd,-1920,-300),at(fullHd,0,0)},{fullHd,at(uhd,0,1080)}}) {
        const auto home = [&](Rect r) { // the display Windows gives it to; a window with a title is at least 136 wide
            r.w = std::max(r.w,136);
            const auto part = [&](Rect s) { const Rect p = intersect(r,s); return std::int64_t(p.w)*p.h; };
            return part(here) > part(next);
        };
        CHECK(!home({here.right()-20,here.bottom()-20,100,100})); // at the pointer
        CHECK(home(birthplace(here)));
    }

    // A burst ends 0.3 s after its last message, an endless one is cut after 2 s.
    SettleWait s;
    CHECK(s.event(10) == .3 && s.event(10.2) == .3 && s.event(11.6) == .3);
    CHECK(s.event(11.9) < .11 && s.event(11.9) > .09 && s.event(20) == .01);
    s.done();
    CHECK(s.event(20) == .3);
    return DONE("displays");
}
