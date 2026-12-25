#include "core/layout.hpp"
#include <cmath>

// The port of Layout.swift and ScreenGarland from Garland.swift. The random numbers are taken in the same
// order, so the garland is the same on both systems. Lengths named *Pt are in 1/96 inch units.
namespace glow {
namespace {
constexpr double marginPt = 44;   // room for the glow and the shadow next to the branch
constexpr double bucketPt = 260;

struct Builder {
    const ModelInfo& model;
    Layout out;
    SplitMix rng;
    double scale, F, k, arm, overlap;
    int index, wire = 0;

    // The distance grows clockwise. origin is the corner of the edge where it starts, outside the screen.
    RectF box(int turn, double originX, double originY, double x, double w, double h) const {
        switch (turn) {
        case 0: return {originX + x*scale, originY, w*scale, h*scale};
        case 1: return {originX - h*scale, originY + x*scale, h*scale, w*scale};
        case 2: return {originX - (x+w)*scale, originY - h*scale, w*scale, h*scale};
        default: return {originX, originY - (x+w)*scale, h*scale, w*scale};
        }
    }

    template<class Distance, class Hidden>
    void place(const PieceInfo& p, int turn, RectF b, Rect clip, bool corner, Distance distance, Hidden hidden) {
        const int id = int(out.placements.size());
        out.placements.push_back({&p,turn,b,corner,clip});
        // The branches are the same on every display, the index changes only the flicker.
        const int family = int(rng.next()*1e6) + (index & 0xFFFF)*7919;
        const double kx = (turn % 2 ? b.h : b.w)/p.width, ky = (turn % 2 ? b.w : b.h)/p.height;
        for (std::size_t i = 0; i < p.sprites.size(); ++i) {
            // On straight parts about 8% of the lamps are off, so equal branches look different.
            if (!corner && rng.next() < .08) continue;
            const Sprite& s = p.sprites[i];
            const double lx = s.x*kx, ly = s.y*ky;
            if (hidden(lx/scale,ly/scale)) continue;
            Lamp lamp;
            lamp.placement = id;
            lamp.sprite = int(i);
            lamp.x = turn == 0 ? b.x+lx : turn == 1 ? b.x+b.w-ly : turn == 2 ? b.x+b.w-lx : b.x+ly;
            lamp.y = turn == 0 ? b.y+ly : turn == 1 ? b.y+lx : turn == 2 ? b.y+b.h-ly : b.y+b.h-lx;
            lamp.s = std::fmod(distance(lx/scale,ly/scale),out.perimeter);
            if (lamp.s < 0) lamp.s += out.perimeter;
            lamp.family = family + s.family;
            lamp.j = std::fmod(rng.next() + (index & 0xFFFF)*.618034,1);
            lamp.g = .88 + rng.next()*.12;
            lamp.channel = (wire + int(i)) % 4;
            out.lamps.push_back(lamp);
        }
        wire += int(p.sprites.size());
    }

    struct Step { const PieceInfo* piece; double x, w, h; };

    // GarlandLayout.weave: pieces in random order, the next one on top of the previous. Every overlap is
    // different, and among the straight pieces there is the end of a branch with a neighbour over its tip,
    // so the drawing does not repeat at equal distances.
    std::vector<Step> weave(double first, double last) {
        std::vector<Step> run;
        if (last <= first) return run;
        std::vector<double> steps;
        const int plain = int(model.strips.size());
        const int kinds = plain + (last-first > 3.2*model.strips[0].width*k);
        std::vector<int> bag;
        int previous = -1;
        for (double x = first;;) {
            if (bag.empty()) {
                for (int i = 0; i < kinds; ++i) bag.push_back(i);
                for (int i = kinds-1; i > 0; --i) std::swap(bag[std::size_t(i)],bag[std::size_t(rng.next()*(i+1))]);
                if (kinds > 1 && bag.back() == previous) std::swap(bag.front(),bag.back());
            }
            int i = bag.back();
            bag.pop_back();
            // The tip has to go under a neighbour, so an end is never the last one.
            if (i >= plain && x+model.end.width*k >= last) i = 0;
            if (i == previous && plain > 1) i = (i+1) % plain;
            previous = i;
            const PieceInfo& p = i >= plain ? model.end : model.strips[std::size_t(i)];
            const double w = p.width*k;
            run.push_back({&p,0,w,0});
            steps.push_back((i >= plain ? w*.78 : w) - overlap*(1+rng.next()*.9));
            if (x+w >= last) break;
            x += steps.back();
        }
        // The rest is shared by all joints, and the last piece ends exactly at the end of the side.
        double sum = 0;
        for (std::size_t i = 0; i+1 < steps.size(); ++i) sum += steps[i];
        const double fit = sum > 0 ? std::min(1.,std::max(0.,last-first-run.back().w)/sum) : 1;
        double x = first;
        for (std::size_t i = 0; i < run.size(); ++i) {
            run[i].x = x;
            run[i].h = F*(.96 + rng.next()*.06); // a light wave along the edge
            x += steps[i]*fit;
        }
        return run;
    }

    void strip(int turn, double originX, double originY, double length, bool before, bool after, double start) {
        // Under a corner piece the branches and their shadows stop: their tips would stick out behind it.
        const double clipA = before ? arm*.5 : -1e4, clipB = after ? length-arm*.5 : 1e4;
        const double lampA = before ? arm-overlap*.6 : -1e4, lampB = after ? length-arm+overlap*.6 : 1e4;
        const RectF c = box(turn,originX,originY,clipA,clipB-clipA,1e4);
        const int cx = int(std::lround(c.x)), cy = int(std::lround(c.y));
        const Rect clip{cx,cy,int(std::lround(c.x+c.w))-cx,int(std::lround(c.y+c.h))-cy};
        const auto run = weave(before ? arm-overlap : -overlap,after ? length-arm+overlap : length+overlap);
        for (std::size_t n = 0; n < run.size(); ++n) {
            const Step& p = run[n];
            if (p.x+p.w <= clipA || p.x >= clipB) continue;
            place(*p.piece,turn,box(turn,originX,originY,p.x,p.w,p.h),clip,false,
                  [&](double lx, double) { return start+p.x+lx; },
                  [&](double lx, double ly) {
                      const double x = p.x+lx;
                      if (x < lampA || x > lampB) return true; // the corner has its own lamps there
                      for (std::size_t i = n+1; i < run.size() && run[i].x < p.x+p.w; ++i)
                          if (covers(*run[i].piece,(x-run[i].x)/run[i].w,ly/run[i].h)) return true;
                      return false;
                  });
        }
    }

    void corner(int turn, double originX, double originY, double start) {
        const PieceInfo& p = model.corner;
        const RectF b = box(turn,originX,originY,0,p.width*k,p.height*k);
        place(p,turn,b,{int(b.x)-10000,int(b.y)-10000,30000,30000},true,
              [&](double lx, double ly) { return start + (lx > ly ? lx : -ly); },[](double, double) { return false; });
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
    Builder b{model,{},SplitMix(7919 + 17),u,F,k,model.corner.arm*k,model.strips[0].overlap*k,screen.index};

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
