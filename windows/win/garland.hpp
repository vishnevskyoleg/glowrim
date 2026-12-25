#pragma once
// The garland of one display: layout, pictures, light and windows together.
#include "core/blend.hpp"
#include "core/light.hpp"
#include "core/slide.hpp"
#include "win/overlay.hpp"

namespace glow {
class Garland {
public:
    Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style, ArtSource& art);
    // False if Windows refused a window. The next frame sends everything again.
    bool frame(double t, double lightTime, double brightness, const POINT* cursor);
    void show(bool visible, double t, bool instant = false);
    void slide(bool up, double t, bool instant = false); // the top branch over a maximized window
    void setStyle(LightStyle style, double t) { light_.setStyle(style,t); }
    void ignite(double t) { light_.ignite(t); out_ = false; }
    void putOut(double t); // the lamps go out one after another, then the windows leave
    // Needs no more frames until something changes.
    bool idle(double t) const;
    bool fading(double t) const { return !fade_.done(t) || (wanted() && !up_.done(t)); }
    bool settled() const { return light_.settled(); }
    bool wanted() const { return wanted_; }
    bool atEdge(POINT cursor) const;
    const ScreenSpec& screen() const { return screen_; }
    std::size_t overlays() const { return overlays_.size(); }
    std::size_t lamps() const { return light_.lamps().size(); }
private:
    Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style,
            ArtSource& art, Layout plan);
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
    bool wanted_ = false;
    bool out_ = false;           // the light was put out and has to be lit again
    double leaveAt_ = 0;         // the windows wait until the lamps are out
    Slide slide_;
    Fade up_;                    // 0 at rest, 1 is up
    double shown_ = 0;           // how far up the windows are drawn now, pixels
    std::vector<Image> resting_; // pictures at rest, only while the branch is up
};
}
