#pragma once
// When the garland hides. A pure table: state in, decision out.
#include "core/settings.hpp"

namespace glow {
struct WindowInfo {
    Rect frame;                 // visible frame, virtual desktop pixels
    bool foreground = false;
    bool desktop = false;       // Progman, WorkerW, the taskbar and other shell windows
    bool own = false;           // Glowrim itself
    bool maximized = false;
    bool caption = false;
};
struct SystemState {
    std::vector<Rect> screens;  // full bounds of displays with a garland, same order as in App
    std::vector<WindowInfo> windows; // visible, top to bottom
    bool displayOff = false, locked = false, asleep = false;
    bool remote = false;        // remote desktop session
    bool energySaver = false, onBattery = false;
    bool animations = true;     // the Windows animation setting
    std::int64_t now = 0;       // Unix seconds
};
enum class Reason { None, Off, Paused, FullScreen, Locked, DisplayOff, Asleep };
struct Decision {
    std::vector<bool> visible;  // per display
    Reason reason = Reason::None; // why all are hidden, None if at least one is visible
    bool eco = false, reduceMotion = false;
    std::int64_t wakeAt = 0;    // Unix seconds to decide again without an event, 0 is never
    bool operator==(const Decision&) const = default;
};
Decision decide(const Settings& settings, const SystemState& state);
std::int64_t nextMorning(std::int64_t now, int utcOffsetSeconds); // Hide until morning

// Opacity of all windows of one display: 0.25 s, starts from the current value.
class Fade {
public:
    explicit Fade(double value = 0) : from_(value), to_(value) {}
    void set(double target, double t, double seconds = .25);
    double at(double t) const;
    bool done(double t) const { return t >= end_; }
    double target() const { return to_; }
private:
    double from_, to_, start_ = 0, end_ = 0;
};
}
