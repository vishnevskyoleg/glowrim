#pragma once
// When the garland hides. A pure table: state in, decision out.
#include "core/settings.hpp"

namespace glow {
struct WindowInfo {
    Rect frame;                 // visible frame, virtual desktop pixels
    bool foreground = false;
    bool desktop = false;       // Progman, WorkerW
    bool shell = false;         // the taskbar, Start, Alt+Tab, notifications
    bool maximized = false;
    bool caption = false;       // has a title bar or a sizing border
    bool topmost = false;
    bool tool = false;          // WS_EX_TOOLWINDOW
    bool owned = false;         // a dialog or a panel of another window
    bool layered = false;
    bool clickThrough = false;  // nobody can work in it: our own garland, overlays of games
};
struct SystemState {
    std::vector<Rect> screens;  // full bounds of displays with a garland, same order as in App
    std::vector<Rect> work;     // work areas of the same displays
    std::vector<WindowInfo> windows; // visible, top to bottom
    bool displayOff = false, asleep = false;
    bool locked = false;        // also: another person is signed in, or remote desktop was closed
    bool remote = false;        // remote desktop session
    bool energySaver = false, onBattery = false;
    int batteryPercent = -1;    // -1: no battery or Windows does not know
    bool callInFront = false;   // a call program is in front and the person wants to hide then
    bool animations = true;     // the Windows animation setting
    std::int64_t now = 0;       // Unix seconds
};
enum class Reason { None, Off, Paused, FullScreen, Locked, DisplayOff, Asleep, Call }; // tests know the numbers
struct Decision {
    std::vector<bool> visible;  // per display
    std::vector<bool> topUp;    // per display: a maximized window is there, see core/slide.hpp
    Reason reason = Reason::None; // why all are hidden, None if at least one is visible
    bool eco = false, reduceMotion = false;
    bool lowBattery = false;    // below 20% without a charger while the garland is lit
    std::int64_t wakeAt = 0;    // Unix seconds to decide again without an event, 0 is never
    int recheck = 0;            // ms until the windows are looked at again without an event, 0 is never
    bool operator==(const Decision&) const = default;
};
Decision decide(const Settings& settings, const SystemState& state);

// A negative level destroys the snow surface, even during a light fade.
int snowLevel(const Settings& settings, const Decision& decision, std::size_t display, std::int64_t now, bool typing);

inline constexpr int lowBatteryPercent = 20;
inline constexpr std::int64_t calmOnBattery = 3*3600; // seconds, the answer "Turn on" to the hint
// Whether to offer the calm light. Once in a lifetime of the settings, and only if it changes something.
bool offerCalm(const Decision& decision, Mode shown, bool offeredBefore);

bool isDesktopClass(std::wstring_view windowClass);
bool isShellClass(std::wstring_view windowClass);
bool covers(Rect window, Rect screen);
// Which displays are taken by a full-screen program. work may be empty.
std::vector<bool> fullScreens(std::span<const Rect> screens, std::span<const Rect> work, std::span<const WindowInfo> windows);

std::int64_t nextMorning(std::int64_t now);  // Hide until morning: the nearest 9:00 by the local clock
std::int64_t nextMorning(std::int64_t now, int utcOffsetSeconds); // the same for a fixed offset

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
