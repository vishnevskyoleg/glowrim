#include "core/blend.hpp"
#include <cmath>

namespace glow {
namespace {
void add(Pixel& q, Pixel p, unsigned k) {
    const unsigned rest = 255-multiply(p.a,k);
    q = {std::uint8_t(multiply(p.b,k)+multiply(q.b,rest)),std::uint8_t(multiply(p.g,k)+multiply(q.g,rest)),
         std::uint8_t(multiply(p.r,k)+multiply(q.r,rest)),std::uint8_t(multiply(p.a,k)+multiply(q.a,rest))};
}
unsigned level(float v) { return unsigned(std::clamp(v,0.f,1.f)*255+.5f); }
}
double hoverOpacity(double d) {
    d = std::abs(d);
    return d <= 60 ? .25 : d >= 150 ? 1 : .25+.75*(d-60)/90;
}
double HoverFade::update(bool close, double t) {
    const double dt = last_ < 0 ? 0 : t-last_;
    last_ = t;
    if (close) left_ = t;
    if (close) value_ = std::min(1.,value_+dt/.2);
    else if (t-left_ > .6) value_ = std::max(0.,value_-dt/.35);
    return value_;
}
Blender::Blender(const Canvas& canvas, int panel) : canvas_(&canvas), panel_(panel) {}

// STUB (light): repaints the whole panel each time anything changed.
Rect Blender::draw(std::span<Pixel> out, std::span<const float> lamps, std::span<const float> buckets, const Hover& hover) {
    const PanelCanvas& p = canvas_->panels[std::size_t(panel_)];
    if (!full_ && hover == lastHover_ && std::ranges::equal(lamps,lastLamps_) && std::ranges::equal(buckets,lastBuckets_)) return {};
    lastLamps_.assign(lamps.begin(),lamps.end());
    lastBuckets_.assign(buckets.begin(),buckets.end());
    lastHover_ = hover;
    full_ = false;
    const std::size_t w = std::size_t(p.rect.w);
    std::fill(out.begin(),out.end(),Pixel{});
    for (const auto& b : p.buckets) {
        const unsigned k = level(buckets[std::size_t(b.bucket)]);
        for (int y = b.rect.y; y < b.rect.bottom(); ++y) for (int x = b.rect.x; x < b.rect.right(); ++x)
            add(out[std::size_t(y)*w+std::size_t(x)],p.glow.at(x,y),k);
    }
    for (std::size_t i = 0; i < out.size(); ++i) add(out[i],p.still.px[i],255);
    for (bool core : {false,true}) for (const auto& l : p.lamps) {
        if (core && l.core < 0) continue; // the sign has no cores
        const Image& s = canvas_->sprites[std::size_t(core ? l.core : l.ember)];
        const int x0 = core ? l.coreX : l.emberX, y0 = core ? l.coreY : l.emberY;
        const Rect r = intersect({x0,y0,s.w,s.h},{0,0,p.rect.w,p.rect.h});
        const unsigned k = level(lamps[std::size_t(l.lamp)]);
        for (int y = r.y; y < r.bottom(); ++y) for (int x = r.x; x < r.right(); ++x)
            add(out[std::size_t(y)*w+std::size_t(x)],s.at(x-x0,y-y0),k);
    }
    if (hover.strength > 0) for (int y = 0; y < p.rect.h; ++y) for (int x = 0; x < p.rect.w; ++x) {
        const double d = (p.rect.w > p.rect.h ? x-hover.x : y-hover.y)/hover.scale;
        const unsigned k = level(float(1-(1-hoverOpacity(d))*hover.strength));
        Pixel& q = out[std::size_t(y)*w+std::size_t(x)];
        q = {multiply(q.b,k),multiply(q.g,k),multiply(q.r,k),multiply(q.a,k)};
    }
    return {0,0,p.rect.w,p.rect.h};
}
}
