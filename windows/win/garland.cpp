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

void Garland::snow(HINSTANCE instance, HWND owner, ArtSource& art, int level, bool eco, double t, bool instant) noexcept {
    if (level < 0) {
        if (falling_) snowFade_.set(0,t,.4);
        falling_ = false;
        if (instant) sky_.reset();
        return;
    }
    if (t < snowRetry_) return;
    try {
        const auto& r = screen_.bounds;
        if (!snow_ || snowLevel_ != level) {
            snow_ = std::make_unique<Snow>(r.w,r.h,screen_.scale,screen_.index,level,eco,art.load(980));
            snowLevel_ = level;
            sky_.reset(); // the old flakes are still in its picture
        } else if (snowEco_ != eco) snow_->setEco(eco);
        snowEco_ = eco;
        if (!sky_) {
            sky_ = std::make_unique<Overlay>(instance,owner,r,true);
            send_ = SendChoice();
            if (!falling_) snowFade_ = Fade(0);
        }
        if (!falling_) snowFade_.set(1,t,instant ? 0 : .6);
        falling_ = true;
    } catch (...) {
        // An optional full-display bitmap may not fit. Keep the lights usable.
        sky_.reset();
        falling_ = false;
        snowRetry_ = t+30;
    }
}

void Garland::adoptSnow(Garland& before) noexcept {
    snow_ = std::move(before.snow_);
    sky_ = std::move(before.sky_);
    snowFade_ = before.snowFade_;
    falling_ = before.falling_;
    snowLevel_ = before.snowLevel_;
    snowEco_ = before.snowEco_;
    snowRetry_ = before.snowRetry_;
    send_ = before.send_;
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

bool Garland::frame(double t, double lightTime, double brightness, const POINT* cursor, bool lights) {
    if (sky_ && !falling_ && snowFade_.done(t)) sky_.reset(); // 8 MB on Full HD and 33 MB on 4K go back to Windows
    if (sky_ && snow_) {
        const double began = seconds();
        const Rect changed = snow_->draw(sky_->pixels(),lightTime);
        // Below 4K the whole picture is small enough. While the snow fades Windows wants all of it anyway.
        const auto pixels = std::int64_t(sky_->rect().w)*sky_->rect().h;
        const bool choice = (pixels >= 6'000'000 || forceParts > 0) && snowFade_.done(t) && !snow_->changes().empty();
        const bool cut = choice && (forceParts < 0 ? send_.parts() : forceParts > 0);
        const double bytes = sky_->sent(), drawn = seconds();
        const auto calls = sky_->calls();
        bool shown = cut && sky_->present(parts_.split(snow_->changes(),32,pixels/128),snowFade_.at(t));
        const bool refused = cut && !shown;
        if (refused) send_.refused(); // the same frame goes whole at once, the snow does not blink
        if (!shown) shown = sky_->present(changed,snowFade_.at(t));
        const double sent = seconds();
        snowSent_ += sky_->sent()-bytes;
        snowCalls_ = sky_->calls()-calls;
        if (choice && shown && !refused && forceParts < 0) send_.took(sent-drawn);
        if (shown) {
            if (!sky_->visible()) sky_->show(true);
        } else sky_->show(false);
        snowCost_ = sent-began;
    } else snowCost_ = 0;
    if (!lights) return true;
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
