#include "core/canvas.hpp"
#include <cmath>
#include <map>

namespace glow {
namespace {
// Area average of source rectangle src into a w x h image, then quarter turns clockwise.
Image shrink(const Image& in, Rect src, int w, int h, int turn) {
    w = std::max(1,w); h = std::max(1,h);
    Image out = turn % 2 ? Image(h,w) : Image(w,h);
    for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) {
        const int x0 = src.x+x*src.w/w, x1 = std::max(x0+1,src.x+(x+1)*src.w/w);
        const int y0 = src.y+y*src.h/h, y1 = std::max(y0+1,src.y+(y+1)*src.h/h);
        unsigned b = 0, g = 0, r = 0, a = 0, n = 0;
        for (int v = y0; v < y1; ++v) for (int i = x0; i < x1; ++i) {
            const Pixel p = in.at(i,v);
            b += p.b; g += p.g; r += p.r; a += p.a; ++n;
        }
        const Pixel p{std::uint8_t(b/n),std::uint8_t(g/n),std::uint8_t(r/n),std::uint8_t(a/n)};
        if (turn == 0) out.at(x,y) = p;
        else if (turn == 1) out.at(h-1-y,x) = p;
        else if (turn == 2) out.at(w-1-x,h-1-y) = p;
        else out.at(y,w-1-x) = p;
    }
    return out;
}
void over(Image& to, const Image& in, int x, int y, double strength) {
    const Rect r = intersect({x,y,in.w,in.h},{0,0,to.w,to.h});
    const unsigned k = unsigned(strength*255+.5);
    for (int v = r.y; v < r.bottom(); ++v) for (int u = r.x; u < r.right(); ++u) {
        const Pixel p = in.at(u-x,v-y);
        Pixel& q = to.at(u,v);
        const unsigned rest = 255-multiply(p.a,k);
        q = {std::uint8_t(multiply(p.b,k)+multiply(q.b,rest)),std::uint8_t(multiply(p.g,k)+multiply(q.g,rest)),
             std::uint8_t(multiply(p.r,k)+multiply(q.r,rest)),std::uint8_t(multiply(p.a,k)+multiply(q.a,rest))};
    }
}
template<class F> Image map(Image in, F f) { for (auto& p : in.px) p = f(p); return in; }
}

// STUB (geometry): correct order and turns, rounded positions, no mirror.
Canvas bake(const Layout& plan, const Look& look, double scale, ArtSource& art) {
    Canvas out;
    for (const Panel& p : plan.panels)
        out.panels.push_back({p.rect,p.edge,Image(p.rect.w,p.rect.h),Image(p.rect.w,p.rect.h),{},{}});
    struct Ready { Image base, glow, wide, contact; int w, h; std::vector<int> ember, core; };
    std::map<std::pair<int,int>,Ready> cache;
    std::vector<const Ready*> ready;
    for (const Placement& pl : plan.placements) {
        const PieceInfo& p = *pl.piece;
        const double k = (pl.turn % 2 ? pl.box.h : pl.box.w)/p.width;
        auto [it,fresh] = cache.try_emplace({p.id,pl.turn});
        Ready& r = it->second;
        if (fresh) {
            auto whole = [&](const Image& i, int pad) {
                return shrink(i,{0,0,i.w,i.h},int(std::lround((p.width+2*pad)*k)),int(std::lround((p.height+2*pad)*k)),pl.turn);
            };
            r.base = whole(map(art.load(resourceId(p.id,Layer::Base)),premultiply),0);
            r.glow = whole(art.load(resourceId(p.id,Layer::Glow)),p.glowPad);
            const Image shade = art.load(resourceId(p.id,Layer::Shadow));
            r.wide = whole(map(shade,wideShadow),p.shadowPad);
            r.contact = whole(map(shade,contactShadow),p.shadowPad);
            const Image atlas = art.load(resourceId(p.id,Layer::Lights));
            for (const Sprite& s : p.sprites) {
                r.ember.push_back(int(out.sprites.size()));
                out.sprites.push_back(shrink(atlas,s.ember,int(std::lround(s.ember.w*k)),int(std::lround(s.ember.h*k)),pl.turn));
                r.core.push_back(int(out.sprites.size()));
                out.sprites.push_back(shrink(atlas,s.core,int(std::lround(s.core.w*k)),int(std::lround(s.core.h*k)),pl.turn));
            }
        }
        ready.push_back(&r);
    }
    for (std::size_t n = 0; n < out.panels.size(); ++n) {
        PanelCanvas& panel = out.panels[n];
        auto each = [&](auto f) {
            for (std::size_t i = 0; i < plan.placements.size(); ++i) {
                const Placement& pl = plan.placements[i];
                f(pl,*ready[i],int(std::lround(pl.box.x))-panel.rect.x,int(std::lround(pl.box.y))-panel.rect.y);
            }
        };
        auto pad = [&](const Placement& pl, int px) { return int(std::lround(px*(pl.turn % 2 ? pl.box.h : pl.box.w)/pl.piece->width)); };
        each([&](const Placement& pl, const Ready& r, int x, int y) { const int d = pad(pl,pl.piece->glowPad); over(panel.glow,r.glow,x-d,y-d,look.lightBackdrop ? .4 : 1); });
        each([&](const Placement& pl, const Ready& r, int x, int y) { const int d = pad(pl,pl.piece->shadowPad); over(panel.still,r.wide,x-d+int(2.5*scale),y-d+int(7*scale),look.lightBackdrop ? .2 : .24); });
        each([&](const Placement& pl, const Ready& r, int x, int y) { const int d = pad(pl,pl.piece->shadowPad); over(panel.still,r.contact,x-d+int(scale),y-d+int(2.5*scale),look.lightBackdrop ? .45 : .4); });
        each([&](const Placement&, const Ready& r, int x, int y) { over(panel.still,r.base,x,y,1); });
        for (std::size_t i = 0; i < plan.lamps.size(); ++i) {
            const Lamp& l = plan.lamps[i];
            const Ready& r = *ready[std::size_t(l.placement)];
            LampDraw d{int(i),r.ember[std::size_t(l.sprite)],r.core[std::size_t(l.sprite)]};
            const Image& e = out.sprites[std::size_t(d.ember)];
            const Image& c = out.sprites[std::size_t(d.core)];
            d.emberX = int(l.x)-e.w/2-panel.rect.x; d.emberY = int(l.y)-e.h/2-panel.rect.y;
            d.coreX = int(l.x)-c.w/2-panel.rect.x; d.coreY = int(l.y)-c.h/2-panel.rect.y;
            if (!intersect({d.emberX,d.emberY,e.w,e.h},{0,0,panel.rect.w,panel.rect.h}).empty()) panel.lamps.push_back(d);
        }
        for (std::size_t i = 0; i < plan.buckets.size(); ++i) {
            Rect r = plan.buckets[i].rect;
            r.x -= panel.rect.x; r.y -= panel.rect.y;
            r = intersect(r,{0,0,panel.rect.w,panel.rect.h});
            if (!r.empty()) panel.buckets.push_back({int(i),r});
        }
    }
    return out;
}
}
