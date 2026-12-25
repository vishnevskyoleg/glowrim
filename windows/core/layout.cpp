#include "core/layout.hpp"
#include <cmath>

// The port of ScreenGarland.build from Garland.swift. The random numbers are taken in the same order,
// so one seed gives the same garland on both systems. Lengths named *Pt are in 1/96 inch units.
namespace glow {
namespace {
constexpr double marginPt = 44;   // room for the glow and the shadow next to the branch
constexpr double bucketPt = 260;

struct Builder {
    const ModelInfo& model;
    Layout out;
    SplitMix rng;
    double scale, F, k, arm, overlap;
    int wire = 0;

    // The distance grows clockwise. origin is the corner of the edge where it starts, outside the screen.
    RectF box(int turn, double originX, double originY, double x, double w, double h) const {
        switch (turn) {
        case 0: return {originX + x*scale, originY, w*scale, h*scale};
        case 1: return {originX - h*scale, originY + x*scale, h*scale, w*scale};
        case 2: return {originX - (x+w)*scale, originY - h*scale, w*scale, h*scale};
        default: return {originX, originY - (x+w)*scale, h*scale, w*scale};
        }
    }

    template<class Distance>
    void place(const PieceInfo& p, int turn, RectF b, bool shadow, bool corner, Distance distance) {
        const int id = int(out.placements.size());
        out.placements.push_back({&p,turn,false,b,shadow,corner});
        const int family = int(rng.next()*1e6);
        const double kx = (turn % 2 ? b.h : b.w)/p.width, ky = (turn % 2 ? b.w : b.h)/p.height;
        for (std::size_t i = 0; i < p.sprites.size(); ++i) {
            // On straight parts about 8% of the lamps are off, so equal branches look different.
            if (!corner && rng.next() < .08) continue;
            const Sprite& s = p.sprites[i];
            const double lx = s.x*kx, ly = s.y*ky;
            Lamp lamp;
            lamp.placement = id;
            lamp.sprite = int(i);
            lamp.x = turn == 0 ? b.x+lx : turn == 1 ? b.x+b.w-ly : turn == 2 ? b.x+b.w-lx : b.x+ly;
            lamp.y = turn == 0 ? b.y+ly : turn == 1 ? b.y+lx : turn == 2 ? b.y+b.h-ly : b.y+b.h-lx;
            lamp.s = std::fmod(distance(lx/scale,ly/scale),out.perimeter);
            if (lamp.s < 0) lamp.s += out.perimeter;
            lamp.family = family + s.family;
            lamp.j = rng.next();
            lamp.g = .88 + rng.next()*.12;
            lamp.channel = (wire + int(i)) % 4;
            out.lamps.push_back(lamp);
        }
        wire += int(p.sprites.size());
    }

    // Pieces without mirroring, in random order, the next one on top of the previous.
    void strip(int turn, double originX, double originY, double length, bool before, bool after, double start) {
        const double a = before ? arm-overlap : -overlap;
        const double b = after ? length-arm+overlap : length+overlap;
        // Under a corner piece the shadow is already there. A second one would make the corner darker.
        const double shadowA = before ? arm*.7 : -1e4, shadowB = after ? length-arm*.7 : 1e4;
        const int count = int(model.strips.size());
        double x = a - rng.next()*model.strips[0].width*k*.5;
        for (int previous = -1; x < b;) {
            int i = int(rng.next()*count) % count;
            if (count > 1 && i == previous) i = (i+1) % count;
            previous = i;
            const PieceInfo& p = model.strips[std::size_t(i)];
            const double w = p.width*k, h = F*(.96 + rng.next()*.06), middle = x+w/2;
            place(p,turn,box(turn,originX,originY,x,w,h),middle > shadowA && middle < shadowB,false,
                  [&](double lx, double) { return start+x+lx; });
            x += w-overlap;
        }
    }

    void corner(int turn, double originX, double originY, double start) {
        const PieceInfo& p = model.corner;
        place(p,turn,box(turn,originX,originY,0,p.width*k,p.height*k),true,true,
              [&](double lx, double ly) { return start + (lx > ly ? lx : -ly); });
    }

    // Windows and glow slices. They never overlap, so half transparent pixels are blended once.
    void panel(Rect r, unsigned edge) {
        if (r.empty()) return;
        out.panels.push_back({r,edge});
        const bool flat = edge == EdgeTop || edge == EdgeBottom;
        const int length = flat ? r.w : r.h;
        const int count = std::max(1,int(std::lround(length/(bucketPt*scale))));
        const double reach = length/(2.0*count);
        for (int i = 0; i < count; ++i) {
            const int a = int(std::int64_t(length)*i/count), b = int(std::int64_t(length)*(i+1)/count);
            Bucket bucket{flat ? Rect{r.x+a,r.y,b-a,r.h} : Rect{r.x,r.y+a,r.w,b-a},{}};
            // The slice follows its own lamps and half a slice around it, also behind the corner.
            const Rect& q = bucket.rect;
            for (std::size_t n = 0; n < out.lamps.size(); ++n) {
                const Lamp& l = out.lamps[n];
                if (l.x >= q.x-reach && l.x <= q.right()+reach && l.y >= q.y-reach && l.y <= q.bottom()+reach)
                    bucket.lamps.push_back(int(n));
            }
            out.buckets.push_back(std::move(bucket));
        }
    }
};
}

Layout layout(const ScreenSpec& screen, const Look& look) {
    const Rect area{screen.work.x-screen.bounds.x,screen.work.y-screen.bounds.y,screen.work.w,screen.work.h};
    if (area.empty() || !(screen.scale > 0)) return {};
    const ModelInfo& model = info(look.model);
    const double u = screen.scale;
    // The short side keeps the branch equally thick when the display is turned. On a landscape
    // display it is the height, as on Mac.
    const double F = std::round(std::min(screen.bounds.w,screen.bounds.h)/u*fraction(look.thickness));
    if (F < 1) return {}; // a display of a few pixels has no room, and the loop below needs a step
    const double k = F/pieceHeight;
    Builder b{model,{},SplitMix(std::uint64_t(screen.index+1)*7919 + 17),u,F,k,model.corner.arm*k,model.strips[0].overlap*k};

    const bool top = look.edges & EdgeTop, right = look.edges & EdgeRight;
    const bool bottom = look.edges & EdgeBottom, left = look.edges & EdgeLeft;
    const double W = area.w/u, H = area.h/u;
    const double sRight = top ? W : 0, sBottom = sRight + (right ? H : 0), sLeft = sBottom + (bottom ? W : 0);
    b.out.depth = F*u;
    b.out.perimeter = std::max(1.0,sLeft + (left ? H : 0));

    // The body stays on the screen, only the tips of the needles go over the edge.
    const double overTop = std::round(.08*F)*u, overSide = std::round(.04*F)*u, overBottom = std::round(.10*F)*u;
    const double x0 = area.x-overSide, y0 = area.y-overTop, x1 = area.right()+overSide, y1 = area.bottom()+overBottom;
    if (top) b.strip(0,area.x,y0,W,left,right,0);
    if (right) b.strip(1,x1,area.y,H,top,bottom,sRight);
    if (left) b.strip(3,x0,area.bottom(),H,bottom,top,sLeft);
    if (bottom) b.strip(2,area.right(),y1,W,right,left,sBottom);
    if (top && left) b.corner(0,x0,y0,0);
    if (top && right) b.corner(1,x1,y0,sRight);
    if (bottom && right) b.corner(2,x1,y1,sBottom);
    if (bottom && left) b.corner(3,x0,y1,sLeft);

    // Large branches throw the glow further than 44 points. A cut would be visible as a line.
    const double margin = std::max(marginPt,model.corner.glowPad*k + 2);
    const int dTop = std::min(int(std::ceil(F*u-overTop+margin*u)),area.h/2);
    const int dBottom = std::min(int(std::ceil(F*u-overBottom+margin*u)),area.h/2);
    const int dSide = std::min(int(std::ceil(F*u-overSide+margin*u)),area.w/2);
    const int from = area.y + (top ? dTop : 0), to = area.bottom() - (bottom ? dBottom : 0);
    if (top) b.panel({area.x,area.y,area.w,dTop},EdgeTop);
    if (right) b.panel({area.right()-dSide,from,dSide,to-from},EdgeRight);
    if (bottom) b.panel({area.x,to,area.w,dBottom},EdgeBottom);
    if (left) b.panel({area.x,from,dSide,to-from},EdgeLeft);
    return std::move(b.out);
}
}
