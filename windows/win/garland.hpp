#pragma once
// The garland of one display: layout, pictures, light and windows together.
#include "core/blend.hpp"
#include "core/light.hpp"
#include "win/overlay.hpp"

namespace glow {
class Garland {
public:
    Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style, ArtSource& art);
    // False if Windows refused a window. The next frame sends everything again.
    bool frame(double t, double lightTime, double brightness, const POINT* cursor);
    void show(bool visible, double t, bool instant = false);
    void setStyle(LightStyle style, double t) { light_.setStyle(style,t); }
    void ignite(double t) { light_.ignite(t); }
    // Needs no more frames until something changes.
    bool idle(double t) const;
    bool fading(double t) const { return !fade_.done(t); }
    bool wanted() const { return fade_.target() > 0; }
    bool atEdge(POINT cursor) const;
    const ScreenSpec& screen() const { return screen_; }
    std::size_t overlays() const { return overlays_.size(); }
    std::size_t lamps() const { return light_.lamps().size(); }
private:
    Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style,
            ArtSource& art, const Layout& plan);
    ScreenSpec screen_;
    double depth_;
    Canvas canvas_;
    LightEngine light_;
    std::vector<std::unique_ptr<Overlay>> overlays_;
    std::vector<Blender> blenders_;
    std::vector<float> lamps_, buckets_;
    std::vector<HoverFade> hover_;
    std::vector<double> dim_;
    std::vector<POINT> lastCursor_;
    Fade fade_;
};
}
