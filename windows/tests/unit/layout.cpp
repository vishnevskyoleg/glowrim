#include "tests/support/test.hpp"
#include "core/layout.hpp"
#include <cmath>
using namespace glow;

namespace {
Rect box(const RectF& b) {
    const int x = int(std::floor(b.x)), y = int(std::floor(b.y));
    return {x,y,int(std::ceil(b.x+b.w))-x,int(std::ceil(b.y+b.h))-y};
}
bool inside(Rect a, Rect b) { return intersect(a,b) == a; }

void check(const ScreenSpec& screen, const Look& look) {
    const Layout l = layout(screen,look);
    const Rect area{screen.work.x-screen.bounds.x,screen.work.y-screen.bounds.y,screen.work.w,screen.work.h};
    const bool top = look.edges & EdgeTop, right = look.edges & EdgeRight;
    const bool bottom = look.edges & EdgeBottom, left = look.edges & EdgeLeft;
    CHECK(int(l.panels.size()) == top+right+bottom+left);

    // Windows stay in the work area and never overlap, slices of the glow fill them exactly.
    long long windows = 0, slices = 0;
    for (std::size_t i = 0; i < l.panels.size(); ++i) {
        const Rect r = l.panels[i].rect;
        CHECK(!r.empty() && inside(r,area));
        CHECK(r.x == area.x || r.right() == area.right());
        CHECK(r.y == area.y || r.bottom() == area.bottom() || l.panels[i].edge & (EdgeLeft|EdgeRight));
        windows += (long long)r.w*r.h;
        for (std::size_t n = 0; n < i; ++n) CHECK(intersect(r,l.panels[n].rect).empty());
    }
    for (std::size_t i = 0; i < l.buckets.size(); ++i) {
        const Bucket& b = l.buckets[i];
        slices += (long long)b.rect.w*b.rect.h;
        CHECK(!b.lamps.empty());
        for (int n : b.lamps) CHECK(n >= 0 && n < int(l.lamps.size()));
        for (std::size_t n = 0; n < i; ++n) CHECK(intersect(b.rect,l.buckets[n].rect).empty());
        bool owned = false;
        for (const Panel& p : l.panels) owned |= inside(b.rect,p.rect);
        CHECK(owned);
    }
    CHECK(windows == slices);

    // Straight pieces of one side go without a gap and without two equal neighbours.
    int corners = 0;
    const Placement* previous = nullptr;
    bool covered[4]{};
    double reached = 0;
    for (const Placement& p : l.placements) {
        const RectF b = p.box;
        if (p.corner) { ++corners; previous = nullptr; continue; }
        const bool flat = p.turn % 2 == 0;
        const double length = flat ? area.w : area.h, size = flat ? b.w : b.h;
        const double from = p.turn == 0 ? b.x-area.x : p.turn == 1 ? b.y-area.y : p.turn == 2 ? area.right()-b.x-b.w : area.bottom()-b.y-b.h;
        const double corner = info(look.model).corner.arm*l.depth/pieceHeight;
        if (!previous || previous->turn != p.turn) CHECK(from <= corner);
        else {
            CHECK(previous->piece != p.piece);
            // The next piece always lies on the previous one, and never at the same distance.
            const double lap = reached-from, usual = info(look.model).strips[0].overlap*l.depth/pieceHeight;
            CHECK(lap > .99*usual);
            CHECK(p.piece != &info(look.model).end || from+size < length+usual);
        }
        reached = from+size;
        covered[p.turn] = reached >= length-corner;
        const Rect c = p.clip;
        const double cut = flat ? c.w : c.h, ends = (p.turn == 0 || p.turn == 2 ? left : top)+(p.turn == 0 || p.turn == 2 ? right : bottom);
        CHECK(ends < 2 || std::abs(cut-(length-corner)) <= 1);
        // Only the tips of the needles go over the edge.
        const double out = p.turn == 0 ? area.y-b.y : p.turn == 1 ? b.x+b.w-area.right() : p.turn == 2 ? b.y+b.h-area.bottom() : area.x-b.x;
        CHECK(out >= 0 && out <= l.depth*.1+screen.scale);
        previous = &p;
    }
    CHECK(corners == (top && left)+(top && right)+(bottom && right)+(bottom && left));
    CHECK(covered[0] == top && covered[1] == right && covered[2] == bottom && covered[3] == left);

    // The distance grows clockwise, so a running light goes around without a jump.
    std::vector<int> on(l.placements.size());
    const double u = screen.scale, slack = .3*l.depth/u;
    const double sRight = top ? area.w/u : 0, sBottom = sRight+(right ? area.h/u : 0), sLeft = sBottom+(bottom ? area.w/u : 0);
    for (const Lamp& a : l.lamps) {
        const Placement& p = l.placements[std::size_t(a.placement)];
        CHECK(a.s >= 0 && a.s < l.perimeter && a.j >= 0 && a.j < 1 && a.g >= .88 && a.g <= 1 && a.channel >= 0 && a.channel < 4);
        CHECK(box(p.box).contains(int(a.x),int(a.y)));
        ++on[std::size_t(a.placement)];
        if (p.corner) continue;
        const double x = (a.x-area.x)/u, y = (a.y-area.y)/u;
        const double s = p.turn == 0 ? x : p.turn == 1 ? sRight+y : p.turn == 2 ? sBottom+area.w/u-x : sLeft+area.h/u-y;
        CHECK(std::abs(std::remainder(a.s-s,l.perimeter)) < 1e-6);
    }
    for (std::size_t i = 0; i < on.size(); ++i) if (l.placements[i].corner) {
        CHECK(on[i] == int(l.placements[i].piece->sprites.size()));
        for (const Lamp& a : l.lamps) if (a.placement == int(i)) {
            // The end of the garland meets its start in the top left corner.
            if (l.placements[i].turn) continue;
            const double x = (a.x-area.x)/u, y = (a.y-area.y)/u;
            CHECK(std::min(std::abs(std::remainder(a.s-x,l.perimeter)),std::abs(std::remainder(a.s+y,l.perimeter))) < slack);
        }
    }
}
}

int main() {
    const Rect sizes[] = {{0,0,1920,1080},{0,0,2560,1440},{-3840,-200,3840,2160},{1920,0,1080,1920},{0,-1440,3440,1440},{0,0,1366,768}};
    int index = 0;
    for (const Rect& r : sizes) for (double scale : {1.,1.25,1.5,1.75,2.}) for (int bar = 0; bar < 5; ++bar) {
        // The taskbar is hidden, below, above, on the left or on the right.
        const int t = int(48*scale);
        const Rect work = bar == 0 ? r : bar == 1 ? Rect{r.x,r.y,r.w,r.h-t} : bar == 2 ? Rect{r.x,r.y+t,r.w,r.h-t}
                        : bar == 3 ? Rect{r.x+t,r.y,r.w-t,r.h} : Rect{r.x,r.y,r.w-t,r.h};
        const Model model = Model(index % 6);
        check({r,work,scale,index % 4,true,L"1"},{model,Thickness(index % 3),EdgeAll,false});
        check({r,work,scale,index % 4,true,L"1"},{model,Thickness::Medium,unsigned(1+index % 15),false});
        ++index;
    }
    // The branches are the same on every display, only the flicker differs.
    const Rect hd{0,0,1920,1080};
    const Layout one = layout({hd,hd,1,0,true,L"1"},{Model::Fir}), two = layout({hd,hd,1,1,false,L"2"},{Model::Fir});
    CHECK(one.lamps.size() == two.lamps.size() && one.placements.size() == two.placements.size());
    int same = 0;
    for (std::size_t i = 0; i < std::min(one.lamps.size(),two.lamps.size()); ++i) {
        CHECK(one.lamps[i].x == two.lamps[i].x && one.lamps[i].y == two.lamps[i].y && one.lamps[i].g == two.lamps[i].g);
        same += one.lamps[i].family == two.lamps[i].family || std::abs(one.lamps[i].j-two.lamps[i].j) < 1e-9;
    }
    CHECK(!same);
    // No lamp shines through the needles of the piece above it.
    for (int m = 0; m < 6; ++m) {
        const Layout l = layout({hd,hd,1,0,true,L"1"},{Model(m)});
        std::size_t all = 0;
        for (const auto& p : l.placements) all += p.piece->sprites.size();
        CHECK(l.lamps.size() > all*.4 && l.lamps.size() < all*.9);
        for (const auto& a : l.lamps) for (std::size_t i = std::size_t(a.placement)+1; i < l.placements.size(); ++i) {
            const Placement &own = l.placements[std::size_t(a.placement)], &p = l.placements[i];
            if (p.turn != own.turn || p.corner || own.corner) continue;
            const double x = (a.x-p.box.x)/p.box.w, y = (a.y-p.box.y)/p.box.h;
            CHECK(!(p.turn == 0 ? covers(*p.piece,x,y) : p.turn == 1 ? covers(*p.piece,y,1-x) : p.turn == 2 ? covers(*p.piece,1-x,1-y) : covers(*p.piece,1-y,x)));
        }
    }
    CHECK(!covers(info(Model::Fir).strips[0],-.01,.5) && !covers(info(Model::Fir).strips[0],.5,1) && covers(info(Model::Fir).strips[0],.5,.5));
    // A turned display has a branch of the same thickness.
    CHECK(layout({{0,0,1080,1920},{0,0,1080,1920},1,0,true,L"1"},{}).depth == layout({{0,0,1920,1080},{0,0,1920,1080},1,0,true,L"1"},{}).depth);
    // Nonsense from the system must not break the program.
    CHECK(layout({{0,0,1920,1080},{},1,0,true,L"1"},{}).panels.empty());
    CHECK(layout({{0,0,1920,1080},{0,0,1920,1080},0,0,true,L"1"},{}).panels.empty());
    for (int n : {1,2,7,60,200}) layout({{0,0,n,n},{0,0,n,n},1,0,true,L"1"},{});
    return DONE("layout");
}
