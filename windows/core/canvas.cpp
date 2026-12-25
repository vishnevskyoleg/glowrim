#include "core/canvas.hpp"
#include <cmath>
#include <map>
#include <tuple>
#include <utility>

namespace glow {
namespace {
// For every screen pixel of one axis: which source pixels it takes and with what weights.
struct Axis {
    int from = 0, count = 0, taps = 0;
    std::vector<int> first;
    std::vector<float> weight;
};

// Needles need the sharp Catmull-Rom curve. The glow and the shadows are blurred already: a tent is
// enough and takes half the time.
double curve(double x, bool sharp) {
    x = std::abs(x);
    if (!sharp) return std::max(0.,1-x);
    return x < 1 ? 1.5*x*x*x - 2.5*x*x + 1 : x < 2 ? -.5*x*x*x + 2.5*x*x - 4*x + 2 : 0;
}

// Source pixels [start, start+size) cover the screen from `at` to `at+length`; only [lo, hi) is needed.
Axis axis(int start, int size, double at, double length, bool reverse, int lo, int hi, bool sharp) {
    Axis a;
    a.from = std::max(lo,int(std::floor(at)));
    a.count = std::min(hi,int(std::ceil(at+length))) - a.from;
    if (a.count <= 0) { a.count = 0; return a; }
    const double step = size/length, wide = std::max(1.0,step), reach = sharp ? 2*wide : wide;
    a.taps = int(std::ceil(2*reach)) + 1;
    a.first.resize(std::size_t(a.count));
    a.weight.resize(std::size_t(a.count)*std::size_t(a.taps));
    for (int i = 0; i < a.count; ++i) {
        double c = (a.from+i+.5-at)*step;
        if (reverse) c = size-c;
        const int first = int(std::ceil(c-.5-reach));
        float* w = &a.weight[std::size_t(i)*std::size_t(a.taps)];
        double sum = 0;
        for (int t = 0; t < a.taps; ++t) sum += curve((first+t+.5-c)/wide,sharp);
        for (int t = 0; t < a.taps; ++t) {
            // Outside the picture everything is transparent, so the weight is simply lost.
            const int n = first+t;
            w[t] = n < 0 || n >= size ? 0.f : float(curve((n+.5-c)/wide,sharp)/sum);
        }
        a.first[std::size_t(i)] = start+first;
    }
    return a;
}

Pixel pack(const float* v, float strength) {
    const float a = std::clamp(v[3]*strength,0.f,255.f);
    auto channel = [&](float c) { return std::uint8_t(std::clamp(c*strength,0.f,a)+.5f); };
    return {channel(v[0]),channel(v[1]),channel(v[2]),std::uint8_t(a+.5f)};
}

Pixel over(Pixel p, Pixel q) {
    const unsigned rest = 255u-p.a;
    return {std::uint8_t(p.b+multiply(q.b,rest)),std::uint8_t(p.g+multiply(q.g,rest)),
            std::uint8_t(p.r+multiply(q.r,rest)),std::uint8_t(p.a+multiply(q.a,rest))};
}

// Draws part of a premultiplied picture into box, turned clockwise, over what is already there.
// origin is the screen position of the first pixel of `to`, clip is in screen pixels.
void draw(Image& to, int originX, int originY, const Image& in, Rect src, RectF box, int turn, double strength, bool sharp, Rect clip) {
    const bool side = turn % 2;
    const Rect free = intersect({originX,originY,to.w,to.h},clip);
    if (free.empty()) return;
    const int loX = free.x, hiX = free.right(), loY = free.y, hiY = free.bottom();
    const Axis u = side ? axis(src.x,src.w,box.y,box.h,turn == 3,loY,hiY,sharp)
                        : axis(src.x,src.w,box.x,box.w,turn == 2,loX,hiX,sharp);
    const Axis v = side ? axis(src.y,src.h,box.x,box.w,turn == 1,loX,hiX,sharp)
                        : axis(src.y,src.h,box.y,box.h,turn == 2,loY,hiY,sharp);
    if (!u.count || !v.count) return;
    int low = src.y+src.h, high = src.y;
    for (int first : v.first) { low = std::min(low,first); high = std::max(high,first+v.taps); }
    low = std::max(low,src.y); high = std::min(high,src.y+src.h);
    if (low >= high) return;
    // First along the branch, then across it.
    const std::size_t row = std::size_t(u.count)*4;
    std::vector<float> rows(std::size_t(high-low)*row);
    for (int y = low; y < high; ++y) {
        const Pixel* line = &in.px[std::size_t(y)*std::size_t(in.w)];
        float* target = &rows[std::size_t(y-low)*row];
        for (int i = 0; i < u.count; ++i, target += 4) {
            const float* w = &u.weight[std::size_t(i)*std::size_t(u.taps)];
            const int first = u.first[std::size_t(i)];
            for (int t = 0; t < u.taps; ++t) if (w[t] != 0) {
                const Pixel p = line[first+t];
                target[0] += w[t]*p.b; target[1] += w[t]*p.g; target[2] += w[t]*p.r; target[3] += w[t]*p.a;
            }
        }
    }
    std::vector<float> sum(row);
    for (int i = 0; i < v.count; ++i) {
        std::fill(sum.begin(),sum.end(),0.f);
        const float* w = &v.weight[std::size_t(i)*std::size_t(v.taps)];
        for (int t = 0; t < v.taps; ++t) if (w[t] != 0) {
            const float* line = &rows[std::size_t(v.first[std::size_t(i)]+t-low)*row];
            for (std::size_t n = 0; n < row; ++n) sum[n] += w[t]*line[n];
        }
        for (int n = 0; n < u.count; ++n) {
            const Pixel p = pack(&sum[std::size_t(n)*4],float(strength));
            if (!p.a) continue;
            Pixel& q = side ? to.at(v.from+i-originX,u.from+n-originY) : to.at(u.from+n-originX,v.from+i-originY);
            q = over(p,q);
        }
    }
}

template<class F> Image map(Image in, F f) { for (auto& p : in.px) p = f(p); return in; }

// Drops an invisible border, the same on opposite sides, so the middle stays in place.
// About a quarter of an ember is like that, and it is blended on every frame.
Image trim(const Image& in) {
    int left = in.w/2, top = in.h/2;
    for (int y = 0; y < in.h; ++y) for (int x = 0; x < in.w; ++x) if (in.at(x,y).a > 2) {
        left = std::min({left,x,in.w-1-x});
        top = std::min({top,y,in.h-1-y});
    }
    if (left*2 >= in.w || top*2 >= in.h) return in;
    Image out(in.w-2*left,in.h-2*top);
    for (int y = 0; y < out.h; ++y) for (int x = 0; x < out.w; ++x) out.at(x,y) = in.at(x+left,y+top);
    return out;
}

double scaleOf(const Placement& p) { return (p.turn % 2 ? p.box.h : p.box.w)/p.piece->width; }

// The picture has a border of `pad` source pixels around the branch.
RectF padded(const Placement& p, int pad, double dx = 0, double dy = 0) {
    const double along = pad*scaleOf(p), across = pad*(p.turn % 2 ? p.box.w : p.box.h)/p.piece->height;
    const double x = p.turn % 2 ? across : along, y = p.turn % 2 ? along : across;
    return {p.box.x-x+dx,p.box.y-y+dy,p.box.w+2*x,p.box.h+2*y};
}

bool sameGroup(const Placement& a, const Placement& b) { return a.turn == b.turn && a.corner == b.corner; }

struct Shade { Image wide, contact; };
struct Lights { std::vector<int> ember, core; };

struct Mask { std::size_t end = 0; Rect rect; Image still; }; // covers the lamps of placements before `end`
}

Canvas bake(const Layout& plan, const Look& look, double scale, ArtSource& art) {
    Canvas out;
    for (const Panel& p : plan.panels) {
        PanelCanvas c;
        c.rect = p.rect;
        c.edge = p.edge;
        c.still = Image(p.rect.w,p.rect.h);
        c.glow = Image(p.rect.w,p.rect.h);
        out.panels.push_back(std::move(c));
    }
    const auto& list = plan.placements;
    auto whole = [](const Image& i) { return Rect{0,0,i.w,i.h}; };

    // Pictures of one kind are freed before the next kind is read: this keeps the peak of memory low.
    {
        std::map<int,Image> glow;
        for (const Placement& p : list) {
            auto [it,fresh] = glow.try_emplace(p.piece->id);
            if (fresh) it->second = art.load(resourceId(p.piece->id,Layer::Glow));
            for (auto& c : out.panels)
                draw(c.glow,c.rect.x,c.rect.y,it->second,whole(it->second),padded(p,p.piece->glowPad),p.turn,look.lightBackdrop ? .4 : 1,false,p.clip);
        }
    }

    // One side or one corner after another: shadows first, then its branches.
    // Sides and corner pieces lie on each other only in the corners of the screen.
    std::vector<Mask> masks;
    Rect area;
    for (const Panel& p : plan.panels) area = unite(area,p.rect);
    const int reach = std::min({int(std::ceil(plan.depth*2.3)),area.w,area.h});
    const Rect corners[] = {{area.x,area.y,reach,reach}, {area.right()-reach,area.y,reach,reach},
                            {area.x,area.bottom()-reach,reach,reach}, {area.right()-reach,area.bottom()-reach,reach,reach}};
    {
        std::map<int,Shade> shades;
        std::map<int,Image> bases;
        for (const Placement& p : list) {
            if (shades.contains(p.piece->id)) continue;
            const Image shade = art.load(resourceId(p.piece->id,Layer::Shadow));
            shades[p.piece->id] = {map(shade,wideShadow),map(shade,contactShadow)};
            bases[p.piece->id] = map(art.load(resourceId(p.piece->id,Layer::Base)),premultiply);
        }
        auto group = [&](Image& to, int x, int y, std::size_t begin, std::size_t end) {
            for (bool wide : {true,false}) for (std::size_t i = begin; i < end; ++i) {
                const Placement& p = list[i];
                const Image& s = wide ? shades[p.piece->id].wide : shades[p.piece->id].contact;
                const double strength = wide ? (look.lightBackdrop ? .20 : .24) : (look.lightBackdrop ? .45 : .40);
                draw(to,x,y,s,whole(s),padded(p,p.piece->shadowPad,(wide ? 2.5 : 1)*scale,(wide ? 7 : 2.5)*scale),p.turn,strength,false,p.clip);
            }
            for (std::size_t i = begin; i < end; ++i) {
                const Image& b = bases[list[i].piece->id];
                draw(to,x,y,b,whole(b),list[i].box,list[i].turn,1,true,list[i].clip);
            }
        };
        for (std::size_t begin = 0, end; begin < list.size(); begin = end) {
            for (end = begin+1; end < list.size() && sameGroup(list[begin],list[end]);) ++end;
            for (auto& c : out.panels) group(c.still,c.rect.x,c.rect.y,begin,end);
            for (const Rect& r : corners) {
                const bool here = std::any_of(&list[begin],&list[begin]+(end-begin),[&](const Placement& p) {
                    return p.box.x < r.right() && p.box.x+p.box.w > r.x && p.box.y < r.bottom() && p.box.y+p.box.h > r.y;
                });
                if (!begin || !here) continue;
                Mask m{begin,r,Image(r.w,r.h)};
                group(m.still,r.x,r.y,begin,end);
                masks.push_back(std::move(m));
            }
        }
    }

    std::map<int,std::pair<Image,Image>> atlases; // embers, cores
    std::map<std::pair<int,int>,Lights> ready;    // piece and turn
    auto store = [&](Image i) { out.sprites.push_back(std::move(i)); return int(out.sprites.size())-1; };
    std::vector<LampDraw> lamps;
    const double unit = plan.depth/pieceHeight;
    for (std::size_t n = 0; n < plan.lamps.size(); ++n) {
        const Lamp& l = plan.lamps[n];
        const Placement& p = list[std::size_t(l.placement)];
        const Sprite& s = p.piece->sprites[std::size_t(l.sprite)];
        auto [atlas,freshAtlas] = atlases.try_emplace(p.piece->id);
        if (freshAtlas) {
            atlas->second.first = art.load(resourceId(p.piece->id,Layer::Lights));
            if (look.lightBackdrop) atlas->second.second = art.load(resourceId(p.piece->id,Layer::LightsL));
        }
        const Image& embers = atlas->second.first;
        const Image& cores = look.lightBackdrop ? atlas->second.second : embers;
        const Rect core = look.lightBackdrop ? s.lightCore : s.core;
        auto [lights,fresh] = ready.try_emplace({p.piece->id,p.turn});
        if (fresh) {
            lights->second.ember.assign(p.piece->sprites.size(),-1);
            lights->second.core.assign(p.piece->sprites.size(),-1);
        }
        auto cut = [&](const Image& from, Rect src) {
            const double w = src.w*unit, h = src.h*unit;
            const int iw = std::max(1,int(std::lround(p.turn % 2 ? h : w))), ih = std::max(1,int(std::lround(p.turn % 2 ? w : h)));
            Image i(iw,ih);
            draw(i,0,0,from,src,{0,0,double(iw),double(ih)},p.turn,1,true,{0,0,iw,ih});
            return trim(i);
        };
        int& ember = lights->second.ember[std::size_t(l.sprite)];
        int& center = lights->second.core[std::size_t(l.sprite)];
        if (ember < 0) { ember = store(cut(embers,s.ember)); center = store(cut(cores,core)); }

        // From the lamp to the middle of a sprite, in picture pixels, then turned like the branch.
        auto position = [&](Rect src, int left, int top, const Image& i) {
            const double kx = scaleOf(p), ky = (p.turn % 2 ? p.box.w : p.box.h)/p.piece->height;
            const double x = (left+src.w/2.0-s.x)*kx, y = (top+src.h/2.0-s.y)*ky;
            const double dx = p.turn == 0 ? x : p.turn == 1 ? -y : p.turn == 2 ? -x : y;
            const double dy = p.turn == 0 ? y : p.turn == 1 ? x : p.turn == 2 ? -y : -x;
            return std::pair{int(std::lround(l.x+dx-i.w/2.0)),int(std::lround(l.y+dy-i.h/2.0))};
        };
        LampDraw d{int(n),ember,center};
        std::tie(d.emberX,d.emberY) = position(s.ember,s.originX,s.originY,out.sprites[std::size_t(ember)]);
        std::tie(d.coreX,d.coreY) = look.lightBackdrop
            ? position(core,s.originX+s.lightCoreX,s.originY+s.lightCoreY,out.sprites[std::size_t(center)])
            : position(core,s.originX+s.coreX,s.originY+s.coreY,out.sprites[std::size_t(center)]);

        // A branch that lies on top hides the lamps under it.
        bool hidden = false;
        for (const Mask& m : masks) {
            if (std::size_t(l.placement) >= m.end) continue;
            auto cover = [&](int& id, int x, int y) {
                const Image& from = out.sprites[std::size_t(id)];
                const Rect r = intersect({x,y,from.w,from.h},m.rect);
                bool changed = false;
                Image i = from;
                for (int v = r.y; v < r.bottom(); ++v) for (int u = r.x; u < r.right(); ++u) {
                    const unsigned rest = 255u-m.still.at(u-m.rect.x,v-m.rect.y).a;
                    if (rest == 255) continue;
                    Pixel& q = i.at(u-x,v-y);
                    q = {multiply(q.b,rest),multiply(q.g,rest),multiply(q.r,rest),multiply(q.a,rest)};
                    changed = true;
                }
                if (!changed) return false;
                bool gone = true;
                const Rect seen = intersect({x,y,i.w,i.h},area);
                for (int v = seen.y; v < seen.bottom(); ++v) for (int u = seen.x; u < seen.right(); ++u) gone &= i.at(u-x,v-y).a <= 2;
                if (!gone || id == d.core) id = store(std::move(i));
                return gone;
            };
            hidden |= cover(d.ember,d.emberX,d.emberY);
            cover(d.core,d.coreX,d.coreY);
        }
        if (!hidden) lamps.push_back(d);
    }

    for (std::size_t n = 0; n < out.panels.size(); ++n) {
        PanelCanvas& panel = out.panels[n];
        const Rect inside{0,0,panel.rect.w,panel.rect.h};
        for (LampDraw d : lamps) {
            d.emberX -= panel.rect.x; d.coreX -= panel.rect.x;
            d.emberY -= panel.rect.y; d.coreY -= panel.rect.y;
            const Image& e = out.sprites[std::size_t(d.ember)];
            if (!intersect({d.emberX,d.emberY,e.w,e.h},inside).empty()) panel.lamps.push_back(d);
        }
        for (std::size_t i = 0; i < plan.buckets.size(); ++i) {
            Rect r = plan.buckets[i].rect;
            r.x -= panel.rect.x; r.y -= panel.rect.y;
            r = intersect(r,inside);
            if (!r.empty()) panel.buckets.push_back({int(i),r});
        }
    }
    return out;
}
}
