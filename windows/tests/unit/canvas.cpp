// Pictures of the garland, checked on simple artwork made here: no files and no Windows needed.
#include "tests/support/test.hpp"
#include "core/canvas.hpp"
#include <cmath>
#include <cstring>
#include <map>
using namespace glow;

namespace {
enum class Kind { Solid, Mark, Lamps };

struct FakeArt : ArtSource {
    Kind kind;
    int loads = 0;
    std::map<int,int> seen;
    explicit FakeArt(Kind k) : kind(k) {}
    Image load(int id) override {
        ++loads; ++seen[id];
        const int piece = id/10*10;
        const Layer layer = Layer(id % 10);
        const PieceInfo* p = nullptr;
        for (const auto& m : models()) {
            for (const auto& s : m.strips) if (s.id == piece) p = &s;
            for (const PieceInfo* s : {&m.corner,&m.end}) if (s->id == piece) p = s;
        }
        if (!p) throw std::runtime_error("unknown picture");
        if (layer == Layer::Lights || layer == Layer::LightsL) {
            int w = 0, h = 0;
            for (const Sprite& s : p->sprites) for (Rect r : {s.ember,s.core,s.lightCore}) { w = std::max(w,r.right()); h = std::max(h,r.bottom()); }
            Image i(w,h);
            for (auto& q : i.px) q = {20,40,60,60};
            return i;
        }
        const int pad = layer == Layer::Glow ? p->glowPad : layer == Layer::Shadow ? p->shadowPad : 0;
        Image i(p->width+2*pad,p->height+2*pad);
        if (layer == Layer::Base) {
            for (int y = 0; y < i.h; ++y) for (int x = 0; x < i.w; ++x) {
                // A corner piece is an L: two arms, the rest is empty.
                if (piece == p->id && p->width == p->height && x > pieceHeight && y > pieceHeight) continue;
                i.at(x,y) = {0,0,0,std::uint8_t(kind == Kind::Lamps ? 0 : 255)};
                if (kind == Kind::Mark && x < 60 && y < 60) i.at(x,y) = {0,0,255,255}; // red, where the piece starts
            }
        } else if (layer == Layer::Glow) for (auto& q : i.px) q = {0,5,10,10};
        return i;
    }
};

Layout single(int turn, const PieceInfo& p, double k) {
    Layout l;
    l.depth = pieceHeight*k;
    const double w = p.width*k, h = p.height*k;
    l.placements.push_back({&p,turn,turn % 2 ? RectF{30,20,h,w} : RectF{30,20,w,h},false,{0,0,1200,1200}});
    l.panels.push_back({{0,0,1200,1200},EdgeTop});
    return l;
}
}

int main() {
    const ModelInfo& spruce = info(Model::Spruce);
    // The start of the branch goes around clockwise, the box is filled to its borders and not further.
    for (int turn = 0; turn < 4; ++turn) for (double k : {.38,.76,1.,1.2}) {
        const Layout l = single(turn,spruce.strips[0],k);
        FakeArt art(Kind::Mark);
        const Canvas c = bake(l,{},1,art);
        const Image& s = c.panels[0].still;
        const RectF b = l.placements[0].box;
        const int x0 = int(std::ceil(b.x)), y0 = int(std::ceil(b.y)), x1 = int(b.x+b.w)-1, y1 = int(b.y+b.h)-1, n = 4;
        const Pixel at[4] = {s.at(x0+n,y0+n),s.at(x1-n,y0+n),s.at(x1-n,y1-n),s.at(x0+n,y1-n)};
        for (int i = 0; i < 4; ++i) { CHECK(at[i].a == 255); CHECK((at[i].r > 200) == (i == turn)); }
        CHECK(s.at(x0-2,y0+n).a == 0 && s.at(x0+n,y0-2).a == 0 && s.at(x1+3,y0+n).a == 0 && s.at(x0+n,y1+3).a == 0);
    }

    // Nothing is drawn outside the clip: neither the branch, nor its glow and shadow.
    for (int turn = 0; turn < 4; ++turn) {
        Layout l = single(turn,spruce.strips[0],1);
        const Rect clip = l.placements[0].clip = {60,50,90,80};
        FakeArt art(Kind::Solid);
        const Canvas c = bake(l,{},1,art);
        for (int y = 0; y < 400; ++y) for (int x = 0; x < 400; ++x) {
            const bool in = clip.contains(x,y);
            if (c.panels[0].still.at(x,y).a != (in ? 255 : 0) || (c.panels[0].glow.at(x,y).a != 0) != in) { CHECK(!"clip"); x = y = 400; }
        }
    }

    // Windows only cut one picture: four of them and one big window give the same bytes.
    for (double scale : {1.,1.25,1.5,2.}) for (unsigned edges : {unsigned(EdgeAll),unsigned(EdgeTop|EdgeLeft),unsigned(EdgeRight|EdgeBottom|EdgeLeft)}) {
        const int w = int(960*scale), h = int(600*scale);
        const ScreenSpec screen{{0,0,w,h},{0,0,w,h-int(40*scale)},scale,1,true,L"1"};
        const Look look{Model::Spruce,Thickness::Lush,edges,edges == EdgeAll && scale > 1.4};
        const Layout cut = layout(screen,look);
        Layout one = cut;
        one.panels = {{{0,0,w,h},EdgeTop}};
        FakeArt a(Kind::Mark), b(Kind::Mark);
        const Canvas x = bake(cut,look,scale,a), y = bake(one,look,scale,b);
        for (const auto& [id,count] : a.seen) CHECK(count == 1); // no picture is decoded twice
        for (const auto& p : x.panels) {
            CHECK(p.still.w == p.rect.w && p.still.h == p.rect.h && p.glow.w == p.rect.w && p.glow.h == p.rect.h);
            bool same = true, legal = true;
            for (int v = 0; v < p.rect.h; ++v) {
                same &= !std::memcmp(&p.still.at(0,v),&y.panels[0].still.at(p.rect.x,p.rect.y+v),std::size_t(p.rect.w)*4);
                same &= !std::memcmp(&p.glow.at(0,v),&y.panels[0].glow.at(p.rect.x,p.rect.y+v),std::size_t(p.rect.w)*4);
            }
            for (const Image* i : {&p.still,&p.glow}) for (const Pixel& q : i->px) legal &= q.b <= q.a && q.g <= q.a && q.r <= q.a;
            CHECK(same && legal);
            for (const auto& d : p.buckets) CHECK(intersect(d.rect,{0,0,p.rect.w,p.rect.h}) == d.rect);
            for (const auto& d : p.lamps) {
                CHECK(d.ember >= 0 && d.ember < int(x.sprites.size()) && d.core >= 0 && d.core < int(x.sprites.size()));
                // Solid branches: a visible lamp may only be on the piece that lies on top.
                CHECK(d.lamp >= 0 && d.lamp < int(cut.lamps.size()));
            }
        }
        // A solid branch has no gap anywhere along the edge, corners included.
        const Image& s = y.panels[0].still;
        const int near = int(cut.depth*.4), bottom = screen.work.h-1-near;
        for (int i = near; i < w-near; ++i) {
            if (edges & EdgeTop) CHECK(s.at(i,near).a == 255);
            if (edges & EdgeBottom) CHECK(s.at(i,bottom).a == 255);
        }
        for (int i = near; i <= bottom; ++i) {
            if (edges & EdgeLeft) CHECK(s.at(near,i).a == 255);
            if (edges & EdgeRight) CHECK(s.at(w-1-near,i).a == 255);
        }
    }

    // Lamps: in the right place on every side, and those under a solid corner are gone.
    for (Model model : {Model::Fir,Model::WhiteSnow}) for (bool solid : {false,true}) {
        const ScreenSpec screen{{0,0,1920,1080},{0,0,1920,1080},1,0,true,L"1"};
        const Look look{model,Thickness::Medium,EdgeAll,solid};
        const Layout l = layout(screen,look);
        FakeArt art(solid ? Kind::Solid : Kind::Lamps);
        const Canvas c = bake(l,look,1,art);
        std::vector<int> drawn(l.lamps.size());
        for (const auto& p : c.panels) for (const auto& d : p.lamps) {
            const Lamp& a = l.lamps[std::size_t(d.lamp)];
            const Image& core = c.sprites[std::size_t(d.core)];
            drawn[std::size_t(d.lamp)] = 1;
            // The core picture has its own offset from the lamp, turned together with the branch.
            const Placement& on = l.placements[std::size_t(a.placement)];
            const Sprite& s = on.piece->sprites[std::size_t(a.sprite)];
            const double k = l.depth/pieceHeight;
            const Rect r = solid ? s.lightCore : s.core;
            double x = s.originX+(solid ? s.lightCoreX : s.coreX)+r.w/2.-s.x, y = s.originY+(solid ? s.lightCoreY : s.coreY)+r.h/2.-s.y;
            for (int i = 0; i < on.turn; ++i) { const double old = x; x = -y; y = old; }
            CHECK(std::abs(p.rect.x+d.coreX+core.w/2.-a.x-x*k) <= 1.6 && std::abs(p.rect.y+d.coreY+core.h/2.-a.y-y*k) <= 1.6);
        }
        for (std::size_t i = 0; i < l.lamps.size(); ++i) {
            const Lamp& a = l.lamps[i];
            const bool corner = l.placements[std::size_t(a.placement)].corner;
            const bool screenful = a.x >= 0 && a.y >= 0 && a.x < 1920 && a.y < 1080;
            if ((corner || !solid) && screenful) CHECK(drawn[i]);
            // Deep under the body of a corner piece nothing of the lamp is left.
            if (solid && !corner && screenful && (a.x < 40 || a.x > 1880) && (a.y < 40 || a.y > 1040)) CHECK(!drawn[i]);
        }
    }

    FakeArt art(Kind::Solid);
    CHECK(bake({},{},1,art).panels.empty() && !art.loads);
    return DONE("canvas");
}
