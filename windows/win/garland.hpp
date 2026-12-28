#pragma once
// The garland of one display: layout, pictures, light and windows together.
#include "core/blend.hpp"
#include "core/snow.hpp"
#include "core/light.hpp"
#include "core/pace.hpp"
#include "core/parts.hpp"
#include "core/slide.hpp"
#include "win/overlay.hpp"

namespace glow {
class Garland {
public:
    Garland(HINSTANCE instance, HWND owner, const ScreenSpec& screen, const Look& look, LightStyle style, ArtSource& art);
    // False if Windows refused a window. The next frame sends everything again.
    // lights false draws only the snow, which moves more often than the lamps change.
    bool frame(double t, double lightTime, double brightness, const POINT* cursor, bool lights = true);
    // A negative level lets the snow fade and then frees its display-sized window. The flakes themselves are
    // remembered: after a pause in typing they go on from the same places.
    void snow(HINSTANCE instance, HWND owner, ArtSource& art, int level, bool eco, double t, bool instant) noexcept;
    bool snowing() const { return sky_ != nullptr; }
    double snowCost() const { return snowCost_; }   // seconds the snow took in the last frame
    double snowSent() const { return snowSent_; }   // bytes given to Windows since the start
    std::size_t snowParts() const { return snowCalls_; } // rectangles in the last frame
    static inline int forceParts = -1;              // tests: 0 whole, 1 parts, -1 the program decides
    // Another garland or size on the same display: the snow goes on, its window is not made again.
    void adoptSnow(Garland& before) noexcept;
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
    std::unique_ptr<Snow> snow_;
    std::unique_ptr<Overlay> sky_;
    Fade snowFade_;
    bool falling_ = false;       // false: the snow is on its way out
    int snowLevel_ = -1;
    bool snowEco_ = false;
    SendChoice send_;
    Parts parts_;
    double snowCost_ = 0, snowSent_ = 0;
    std::size_t snowCalls_ = 0;
    double snowRetry_ = 0;       // Windows had no memory for the field, not before this time again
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
