#include "win/garland.hpp"
#include "core/sign.hpp"
#include <cmath>

namespace glow {
namespace {
// The sign joins the plan after the pictures are ready: it is not a part of the branches.
Canvas pictures(Layout& plan, const ScreenSpec& screen, const Look& look, ArtSource& art) {
    Canvas out = bake(plan,look,screen.scale,art);
    addSign(plan,out,screen,look,art);
    return out;
}
}
Garland::Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style, ArtSource& art)
    : Garland(instance,owner,screen,look,style,art,layout(screen,look)) {}

Garland::Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style,
                 ArtSource& art, Layout plan)
    : screen_(screen), depth_(plan.depth), canvas_(pictures(plan,screen,look,art)), light_(plan,style),
      slide_(look.edges & EdgeTop ? plan.depth : 0,{screen.work.x-screen.bounds.x,screen.work.y-screen.bounds.y,screen.work.w,screen.work.h},screen.scale) {
    for (int i = 0; i < int(canvas_.panels.size()); ++i) {
        Rect r = canvas_.panels[std::size_t(i)].rect;
        r.x += screen.bounds.x;
        r.y += screen.bounds.y;
        overlays_.push_back(std::make_unique<Overlay>(instance,owner,r));
        blenders_.emplace_back(canvas_,i);
    }
    // Every blender has its own copy of what is seen. From here only the places of the panels are needed.
    canvas_.sprites = {};
    for (PanelCanvas& p : canvas_.panels) p.still = p.glow = Image();
    hover_.resize(overlays_.size());
    dim_.resize(overlays_.size());
    lastCursor_.resize(overlays_.size());
}

bool Garland::atEdge(POINT c) const {
    const Rect& w = screen_.work;
    if (!w.contains(int(c.x),int(c.y))) return false;
    return c.x < w.x+depth_ || c.y < w.y+depth_ || c.x >= w.right()-depth_ || c.y >= w.bottom()-depth_;
}

void Garland::show(bool visible, double t, bool instant) {
    if (visible == wanted_) return;
    if (visible && out_) ignite(t);
    wanted_ = visible;
    leaveAt_ = 0;
    fade_.set(visible ? 1 : 0,t,instant ? 0 : .25);
    if (visible) for (auto& b : blenders_) b.invalidate();
}

void Garland::putOut(double t) {
    if (!wanted_) return;
    light_.extinguish(t);
    out_ = true;
    wanted_ = false;
    leaveAt_ = t+1.6;
}
void Garland::slide(bool up, double t, bool instant) {
    if ((up_.target() > 0) != up) up_.set(up,t,instant || !wanted() ? 0 : .35);
}

bool Garland::frame(double t, double lightTime, double brightness, const POINT* cursor) {
    if (leaveAt_ && t >= leaveAt_) { leaveAt_ = 0; fade_.set(0,t,.2); }
    const double opacity = fade_.at(t);
    if (!wanted_ && !leaveAt_ && fade_.done(t)) {
        for (auto& o : overlays_) if (o->visible()) o->show(false);
        return true;
    }
    light_.frame(lightTime);
    auto scaled = [&](std::span<const float> from, std::vector<float>& to) {
        to.resize(from.size());
        for (std::size_t i = 0; i < to.size(); ++i) to[i] = from[i]*float(brightness);
    };
    scaled(light_.lamps(),lamps_);
    scaled(light_.buckets(),buckets_);
    const double up = up_.at(t)*slide_.travel();
    if ((up > 0) != !resting_.empty()) {
        // The pictures move to their own memory and back. The windows get everything again.
        resting_.clear();
        if (up > 0) for (const auto& p : canvas_.panels)
            resting_.push_back(slide_.moves(p) ? Image(p.rect.w,p.rect.h) : Image());
        for (auto& b : blenders_) b.invalidate();
    }
    const bool moved = up != shown_;
    shown_ = up;
    bool good = true, touched = moved;
    std::vector<Rect> changed(overlays_.size());
    for (std::size_t i = 0; i < overlays_.size(); ++i) {
        const Rect r = overlays_[i]->rect();
        const bool close = cursor && (!canvas_.panels[i].edge || atEdge(*cursor)) && r.contains(int(cursor->x),int(cursor->y));
        if (close) lastCursor_[i] = *cursor;
        dim_[i] = hover_[i].update(close,t);
        Hover hover;
        const bool aside = !resting_.empty() && !resting_[i].px.empty();
        if (dim_[i] > 0) {
            double y = lastCursor_[i].y;
            if (aside) y = slide_.source(y-screen_.bounds.y,up)+screen_.bounds.y;
            hover = {double(lastCursor_[i].x-r.x),y-r.y,dim_[i],screen_.scale};
        }
        changed[i] = blenders_[i].draw(aside ? std::span(resting_[i].px) : overlays_[i]->pixels(),lamps_,buckets_,hover);
        touched = touched || (aside && !changed[i].empty());
    }
    for (std::size_t i = 0; i < overlays_.size(); ++i) {
        if (touched && !resting_.empty() && !resting_[i].px.empty()) {
            const Rect r = canvas_.panels[i].rect;
            slide_.draw(overlays_[i]->pixels(),canvas_.panels,i,resting_,up);
            changed[i] = unite(changed[i],{0,0,r.w,std::min(r.h,slide_.bottom()-r.y)});
        }
        if (!overlays_[i]->present(changed[i],opacity)) {
            blenders_[i].invalidate();
            good = false;
        }
        if (good && !overlays_[i]->visible()) overlays_[i]->show(true);
    }
    return good;
}

bool Garland::idle(double t) const {
    if (fading(t) || leaveAt_) return false;
    if (!wanted()) return std::ranges::none_of(overlays_,[](const auto& o) { return o->visible(); });
    return light_.still(t) && std::ranges::all_of(dim_,[](double d) { return d == 0; });
}
}
