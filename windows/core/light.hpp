#pragma once
// Brightness of every lamp and glow bucket at a moment. Pure, the caller owns the clock.
#include "core/layout.hpp"

namespace glow {
struct LightStyle {
    Mode mode = Mode::Twinkle;
    Speed speed = Speed::Normal;
    bool eco = false;            // energy saver: 10 frames a second instead of 15
    bool reduceMotion = false;   // Windows animations are off: constant light, no frames
    bool operator==(const LightStyle&) const = default;
};
// The steady light drifts by 6% in 5 to 9 seconds: in this time by less than 3 levels of 255.
inline constexpr double steadyStep = .3;
constexpr int framesPerSecond(const LightStyle& s) { return s.eco ? 10 : 15; }

class LightEngine {
public:
    // Lamps, buckets and perimeter are copied, the layout may be gone later.
    LightEngine(const Layout& layout, LightStyle style);
    // Changes mode or speed at time t, seconds. Lamps move to the new brightness without a jump.
    void setStyle(LightStyle style, double t);
    // Start: lamps light up one after another around the screen. Off: they go out the same way.
    void ignite(double t);
    void extinguish(double t);
    // 0...1, without the brightness setting. The caller multiplies.
    void frame(double t);
    std::span<const float> lamps() const { return lamps_; }
    std::span<const float> buckets() const { return buckets_; }
    // All displays share the time of the mode. Tests start it again: the next frame counts from zero.
    static void restartClock();
    // True when frames after t stay the same: the timer can stop.
    bool still(double t) const;
    // The steady light with no change going on: a frame every steadyStep is enough.
    bool settled() const;
private:
    struct State;
    std::shared_ptr<State> state_;
    std::vector<float> lamps_, buckets_;
};
}
