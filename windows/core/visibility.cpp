#include "core/visibility.hpp"
#include "core/slide.hpp"
#include <cmath>
#include <ctime>

namespace glow {
bool isDesktopClass(std::wstring_view name) { return name == L"Progman" || name == L"WorkerW"; }

bool isShellClass(std::wstring_view name) {
    static constexpr std::wstring_view names[] = {
        L"Shell_TrayWnd", L"Shell_SecondaryTrayWnd", L"NotifyIconOverflowWindow", L"TopLevelWindowForOverflowXamlIsland",
        L"XamlExplorerHostIslandWindow", L"XamlExplorerHostIslandWindow_WASDK", L"Windows.UI.Core.CoreWindow",
        L"MultitaskingViewFrame", L"ForegroundStaging", L"TaskListThumbnailWnd", L"TaskSwitcherWnd",
        L"Shell_InputSwitchTopLevelWindow", L"EdgeUiInputTopWndClass"
    };
    return std::ranges::find(names,name) != std::end(names);
}

// Some players and games miss the edge by a pixel.
bool covers(Rect w, Rect s) {
    constexpr int slack = 2;
    return !w.empty() && w.x <= s.x+slack && w.y <= s.y+slack && w.right() >= s.right()-slack && w.bottom() >= s.bottom()-slack;
}

namespace {
bool fills(const WindowInfo& w, Rect screen, Rect work) {
    if (!covers(w.frame,screen)) return false;
    // A maximized window stops at the taskbar, so over a taskbar only a full-screen one gets here.
    // When the taskbar hides itself both have the same size. The title bar and the border tell
    // them apart: full-screen programs take them off.
    return !covers(work,screen) || !(w.maximized && w.caption);
}
}

// The first ordinary window on a display decides. So Alt+Tab to a small window brings the garland
// back even if a game is still behind it, and focus on another display changes nothing.
std::vector<bool> fullScreens(std::span<const Rect> screens, std::span<const Rect> work, std::span<const WindowInfo> windows) {
    std::vector<bool> full(screens.size()), done(screens.size());
    for (const WindowInfo& w : windows) {
        // Many programs keep a helper window of a few pixels.
        if (w.shell || w.clickThrough || w.frame.w < 64 || w.frame.h < 32) continue;
        // Overlays of recorders and game launchers cover a display, but nobody works in them.
        if (w.layered && w.topmost && !w.foreground) continue;
        // Dialogs, palettes and pinned windows lie over a film without ending it.
        const bool passing = w.owned || w.tool || w.topmost;
        const std::int64_t area = std::int64_t(w.frame.w)*w.frame.h;
        for (std::size_t i = 0; i < screens.size(); ++i) {
            if (done[i]) continue;
            const Rect part = intersect(w.frame,screens[i]);
            if (w.desktop) {
                // Win+D lifts the desktop above windows that cannot be minimized.
                done[i] = covers(w.frame,screens[i]);
            } else if (fills(w,screens[i],i < work.size() ? work[i] : screens[i])) {
                full[i] = done[i] = true;
            } else if (!passing && std::int64_t(part.w)*part.h*2 >= area) {
                done[i] = true;
            }
        }
    }
    return full;
}

int snowLevel(const Settings& s, const Decision& d, std::size_t display, std::int64_t now, bool typing) {
    if (!s.snow || d.reduceMotion || display >= d.visible.size() || !d.visible[display]
        || s.calmUntil > now || (s.calmWhileTyping && typing)) return -1;
    return s.snowfall;
}

Decision decide(const Settings& s, const SystemState& st) {
    Decision d;
    d.eco = st.energySaver || st.onBattery;
    // Over remote desktop every frame goes through the network, so the light is even.
    d.reduceMotion = !st.animations || st.remote;
    const bool paused = s.hiddenUntil > st.now;
    const Reason away = st.asleep ? Reason::Asleep : st.locked ? Reason::Locked : st.displayOff ? Reason::DisplayOff : Reason::None;
    d.reason = !s.enabled ? Reason::Off : paused ? Reason::Paused : away != Reason::None ? away
             : st.callInFront ? Reason::Call : Reason::None;
    // While the PC is away no timer runs. Unlocking and waking up ask again.
    if (d.reason == Reason::Paused && away == Reason::None) d.wakeAt = s.hiddenUntil;
    if (d.reason != Reason::None) {
        d.visible.assign(st.screens.size(),false);
        return d;
    }
    d.lowBattery = !st.screens.empty() && st.onBattery && st.batteryPercent >= 0 && st.batteryPercent < lowBatteryPercent;
    d.visible.assign(st.screens.size(),true);
    if (st.screens.empty()) return d;
    if (s.edges & EdgeTop) d.topUp = topTaken(st.screens,st.work,st.windows);
    if (!s.hideInFullScreen) {
        if (s.edges & EdgeTop) d.recheck = 2000;
        return d;
    }
    d.visible = fullScreens(st.screens,st.work,st.windows);
    d.visible.flip();
    const bool any = std::ranges::find(d.visible,true) != d.visible.end();
    if (!any) {
        d.reason = Reason::FullScreen;
        d.lowBattery = false; // a film is not the moment for a hint
    }
    // Windows reports nearly every change. The slow look notices a program that was killed.
    d.recheck = any ? 2000 : 5000;
    return d;
}

bool offerCalm(const Decision& d, Mode shown, bool offeredBefore) {
    return d.lowBattery && !offeredBefore && shown != Mode::Steady && shown != Mode::Breathe;
}

std::int64_t nextMorning(std::int64_t now, int offset) {
    const std::int64_t local = now+offset, day = 86400, nine = 9*3600;
    std::int64_t next = local/day*day+nine;
    if (next <= local) next += day;
    return next-offset;
}
std::int64_t nextMorning(std::int64_t now) {
    const std::time_t t = std::time_t(now);
    std::tm day{};
#ifdef _WIN32
    const bool good = localtime_s(&day,&t) == 0;
#else
    const bool good = localtime_r(&t,&day) != nullptr;
#endif
    if (!good) return nextMorning(now,0);
    if (day.tm_hour >= 9) ++day.tm_mday;
    day.tm_hour = 9;
    day.tm_min = day.tm_sec = 0;
    day.tm_isdst = -1; // the clock may change during the night
    const std::time_t at = std::mktime(&day);
    return at == std::time_t(-1) ? nextMorning(now,0) : std::int64_t(at);
}

void Fade::set(double target, double t, double seconds) {
    from_ = at(t); to_ = target; start_ = t;
    // Turning back halfway takes half the time.
    end_ = t+seconds*std::min(1.,std::abs(to_-from_));
}
double Fade::at(double t) const {
    if (t >= end_) return to_;
    if (t <= start_) return from_;
    const double k = (t-start_)/(end_-start_);
    return from_+(to_-from_)*k*k*(3-2*k);
}
}
