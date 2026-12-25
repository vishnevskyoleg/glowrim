#include "core/layout.hpp"
#include <cmath>

namespace glow {
// STUB (geometry): straight pieces on each edge, no corners, no waves, a rough order.
Layout layout(const ScreenSpec& screen, const Look& look) {
    Layout out;
    const Rect area{screen.work.x-screen.bounds.x,screen.work.y-screen.bounds.y,screen.work.w,screen.work.h};
    const ModelInfo& model = info(look.model);
    const double F = std::round(area.h*fraction(look.thickness)), k = F/pieceHeight, u = 1/screen.scale;
    const int depth = int(F + 44*screen.scale);
    out.depth = F;
    out.perimeter = 2*(area.w+area.h)*u;
    SplitMix rng(std::uint64_t(screen.index+1)*7919 + 17);
    const Rect panels[4] = {{area.x,area.y,area.w,depth}, {area.right()-depth,area.y+depth,depth,area.h-2*depth},
                            {area.x,area.bottom()-depth,area.w,depth}, {area.x,area.y+depth,depth,area.h-2*depth}};
    double start = 0;
    int wire = 0;
    for (int turn = 0; turn < 4; ++turn) {
        const double length = turn % 2 ? area.h : area.w;
        if (look.edges & (1u << turn)) {
            out.panels.push_back({panels[turn],1u << turn});
            Bucket bucket{panels[turn],{}};
            std::size_t n = 0;
            for (double x = 0; x < length; ++n) {
                const PieceInfo& p = model.strips[n % model.strips.size()];
                const double w = p.width*k;
                Placement place{&p,turn,false,{},true,false};
                switch (turn) {
                case 0: place.box = {area.x+x,double(area.y),w,F}; break;
                case 1: place.box = {area.right()-F,area.y+x,F,w}; break;
                case 2: place.box = {area.right()-x-w,area.bottom()-F,w,F}; break;
                default: place.box = {double(area.x),area.bottom()-x-w,F,w}; break;
                }
                const int family = int(rng.next()*1e6);
                for (std::size_t i = 0; i < p.sprites.size(); ++i) {
                    const Sprite& sp = p.sprites[i];
                    const double lx = sp.x*k, ly = sp.y*k;
                    const RectF b = place.box;
                    const double px = turn == 0 ? b.x+lx : turn == 1 ? b.x+b.w-ly : turn == 2 ? b.x+b.w-lx : b.x+ly;
                    const double py = turn == 0 ? b.y+ly : turn == 1 ? b.y+lx : turn == 2 ? b.y+b.h-ly : b.y+b.h-lx;
                    bucket.lamps.push_back(int(out.lamps.size()));
                    out.lamps.push_back({int(out.placements.size()),int(i),px,py,(start+x+lx)*u,family+sp.family,
                                         rng.next(),.88+rng.next()*.12,wire++ % 4});
                }
                out.placements.push_back(place);
                x += w-p.overlap*k;
            }
            out.buckets.push_back(std::move(bucket));
        }
        start += length;
    }
    return out;
}
}
