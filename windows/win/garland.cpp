#include "win/garland.hpp"

namespace glow {
Garland::Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style, ArtSource& art)
    : Garland(instance,owner,screen,look,style,art,layout(screen,look)) {}

Garland::Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style,
                 ArtSource& art, const Layout& plan)
    : screen_(screen), depth_(plan.depth), canvas_(bake(plan,look,screen.scale,art)), light_(plan,style) {
    for (int i = 0; i < int(canvas_.panels.size()); ++i) {
        Rect r = canvas_.panels[std::size_t(i)].rect;
        r.x += screen.bounds.x;
        r.y += screen.bounds.y;
        overlays_.push_back(std::make_unique<Overlay>(instance,owner,r));
        blenders_.emplace_back(canvas_,i);
    }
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
    if (visible == wanted()) return;
    fade_.set(visible ? 1 : 0,t,instant ? 0 : .25);
    if (visible) for (auto& b : blenders_) b.invalidate();
}

bool Garland::frame(double t, double lightTime, double brightness, const POINT* cursor) {
    const double opacity = fade_.at(t);
    if (!wanted() && fade_.done(t)) {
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
    bool good = true;
    for (std::size_t i = 0; i < overlays_.size(); ++i) {
        const Rect r = overlays_[i]->rect();
        const bool close = cursor && atEdge(*cursor) && r.contains(int(cursor->x),int(cursor->y));
        if (close) lastCursor_[i] = *cursor;
        dim_[i] = hover_[i].update(close,t);
        Hover hover;
        if (dim_[i] > 0) hover = {double(lastCursor_[i].x-r.x),double(lastCursor_[i].y-r.y),dim_[i],screen_.scale};
        const Rect dirty = blenders_[i].draw(overlays_[i]->pixels(),lamps_,buckets_,hover);
        if (!overlays_[i]->present(dirty,opacity)) {
            blenders_[i].invalidate();
            good = false;
        }
        if (good && !overlays_[i]->visible()) overlays_[i]->show(true);
    }
    return good;
}

bool Garland::idle(double t) const {
    if (!fade_.done(t)) return false;
    if (!wanted()) return std::ranges::none_of(overlays_,[](const auto& o) { return o->visible(); });
    return light_.still(t) && std::ranges::all_of(dim_,[](double d) { return d == 0; });
}
}
