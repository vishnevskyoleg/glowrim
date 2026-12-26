#include "win/watch.hpp"
#include "win/calm.hpp"
#include <dwmapi.h>
#include <wtsapi32.h>
#include <cstring>
#include <ctime>

namespace glow {
namespace {
// Own copies: MinGW and older SDKs do not have all of them.
constexpr GUID sessionDisplay{0x2B84C20E,0xAD23,0x4DDF,{0x93,0xDB,0x05,0xFF,0xBD,0x7E,0xFC,0xA5}};
constexpr GUID batterySaver{0xE00958C0,0xC213,0x4ACE,{0xAC,0x77,0xFE,0xCC,0xED,0x2E,0xEE,0xA5}};
constexpr GUID energySaver{0x550E8400,0xE29B,0x41D4,{0xA7,0x16,0x44,0x66,0x55,0x44,0x00,0x00}}; // Windows 11 24H2
constexpr GUID batteryLeft{0xA7AD8041,0xB45A,0x4CAE,{0x87,0xA3,0xEE,0xCB,0xB4,0x68,0xA9,0xE1}};
constexpr GUID powerSource{0x5D3E9A59,0xE9D5,0x4B00,{0xA6,0xBD,0xFF,0x34,0xFF,0x51,0x65,0x48}};

enum : UINT_PTR { Settle = timer::Visibility, Recheck, Pause, Unlock };
constexpr UINT settleTime = 150; // a switch to full screen is a burst of events

Rect rect(const RECT& r) { return {int(r.left),int(r.top),int(r.right-r.left),int(r.bottom-r.top)}; }

struct Found { std::vector<WindowInfo> windows; std::vector<HWND> handles; HWND front{}; };

BOOL CALLBACK collect(HWND w, LPARAM p) noexcept {
    // Called from Windows, so no exception may leave.
    try {
        auto& found = *reinterpret_cast<Found*>(p);
        if (!IsWindowVisible(w) || IsIconic(w)) return TRUE;
        // Windows of other virtual desktops and sleeping store apps are "visible" but cloaked.
        DWORD cloaked = 0;
        if (SUCCEEDED(DwmGetWindowAttribute(w,DWMWA_CLOAKED,&cloaked,sizeof(cloaked))) && cloaked) return TRUE;
        RECT r{};
        // Without the invisible sizing border, in physical pixels.
        if (FAILED(DwmGetWindowAttribute(w,DWMWA_EXTENDED_FRAME_BOUNDS,&r,sizeof(r))) && !GetWindowRect(w,&r)) return TRUE;
        if (r.right <= r.left || r.bottom <= r.top) return TRUE;
        BYTE alpha = 255;
        DWORD kind = 0;
        if (GetLayeredWindowAttributes(w,nullptr,&alpha,&kind) && (kind & LWA_ALPHA) && !alpha) return TRUE; // invisible
        wchar_t name[128]{};
        GetClassNameW(w,name,ARRAYSIZE(name));
        const LONG_PTR style = GetWindowLongPtrW(w,GWL_STYLE), ex = GetWindowLongPtrW(w,GWL_EXSTYLE);
        WindowInfo i;
        i.frame = rect(r);
        i.foreground = w == found.front;
        i.desktop = isDesktopClass(name);
        i.shell = isShellClass(name);
        i.maximized = IsZoomed(w) != 0;
        i.caption = (style & WS_CAPTION) == WS_CAPTION || (style & WS_THICKFRAME) != 0;
        i.topmost = (ex & WS_EX_TOPMOST) != 0;
        i.tool = (ex & WS_EX_TOOLWINDOW) != 0;
        i.owned = GetWindow(w,GW_OWNER) != nullptr && !(ex & WS_EX_APPWINDOW);
        i.layered = (ex & WS_EX_LAYERED) != 0;
        i.clickThrough = (ex & (WS_EX_TRANSPARENT | WS_EX_NOACTIVATE)) != 0;
        found.windows.push_back(i);
        found.handles.push_back(w);
        return TRUE;
    } catch (...) { return FALSE; }
}

bool lockedNow() {
    WTSINFOEXW* info = nullptr;
    DWORD size = 0;
    if (!WTSQuerySessionInformationW(WTS_CURRENT_SERVER_HANDLE,WTS_CURRENT_SESSION,WTSSessionInfoEx,
                                     reinterpret_cast<LPWSTR*>(&info),&size) || !info) return false;
    const bool locked = size >= sizeof(*info) && info->Level == 1
        && info->Data.WTSInfoExLevel1.SessionFlags == WTS_SESSIONSTATE_LOCK;
    WTSFreeMemory(info);
    return locked;
}
}

struct VisibilityWatch::State {
    HWND window{};
    UINT explorerStarted = RegisterWindowMessageW(L"TaskbarCreated");
    std::vector<HPOWERNOTIFY> power;
    std::vector<HWINEVENTHOOK> hooks;      // rare events of all programs
    std::vector<DWORD> threads;            // windows followed closely
    std::vector<HWINEVENTHOOK> close;      // their hooks
    bool session = false;
    bool displayOff = false, asleep = false, locked = false, detached = false, saver = false;
    bool settling = false;
    unsigned testPower = 255;

    static State* current; // a hook gets no pointer of ours
    static void CALLBACK event(HWINEVENTHOOK, DWORD id, HWND w, LONG object, LONG child, DWORD, DWORD) noexcept {
        if (!current || !w) return;
        // Carets, cursors and controls inside windows are of no interest.
        if (id >= EVENT_OBJECT_CREATE && (object != OBJID_WINDOW || child != CHILDID_SELF)) return;
        if (const HWND root = GetAncestor(w,GA_ROOT); root && root != w) return;
        current->settle();
    }
    // The first event starts the wait and later ones join it, so a dragged window cannot postpone the answer.
    void settle() {
        if (!settling) settling = SetTimer(window,Settle,settleTime,nullptr) != 0;
    }
    void ask() const { PostMessageW(window,msg::Visibility,0,0); }

    static void unhook(std::vector<HWINEVENTHOOK>& list) {
        for (HWINEVENTHOOK h : list) UnhookWinEvent(h);
        list.clear();
    }
    static void hook(std::vector<HWINEVENTHOOK>& list, DWORD first, DWORD last, DWORD thread = 0, DWORD skip = WINEVENT_SKIPOWNPROCESS) {
        if (HWINEVENTHOOK h = SetWinEventHook(first,last,nullptr,event,0,thread,WINEVENT_OUTOFCONTEXT|skip))
            list.push_back(h);
    }
    // Move and close events of every program would wake us at each mouse move. Only the window in
    // front and the full-screen ones matter.
    void follow(std::vector<DWORD> wanted) {
        std::ranges::sort(wanted);
        wanted.erase(std::unique(wanted.begin(),wanted.end()),wanted.end());
        if (wanted == threads) return;
        unhook(close);
        threads = std::move(wanted);
        for (DWORD t : threads) {
            hook(close,EVENT_OBJECT_DESTROY,EVENT_OBJECT_HIDE,t);
            hook(close,EVENT_OBJECT_LOCATIONCHANGE,EVENT_OBJECT_LOCATIONCHANGE,t);
        }
    }
};
VisibilityWatch::State* VisibilityWatch::State::current = nullptr;

VisibilityWatch::VisibilityWatch(Host& host) : host_(host), state_(std::make_unique<State>()) {
    State& s = *state_;
    s.window = host.window();
    State::current = &s;
    // Each registration answers at once with the present value.
    for (const GUID* id : {&sessionDisplay,&batterySaver,&energySaver,&batteryLeft,&powerSource})
        if (HPOWERNOTIFY p = RegisterPowerSettingNotification(s.window,id,DEVICE_NOTIFY_WINDOW_HANDLE)) s.power.push_back(p);
    s.session = WTSRegisterSessionNotification(s.window,NOTIFY_FOR_THIS_SESSION) != 0;
    // After an update Windows may sign in, start the programs and lock the screen before we listen.
    s.locked = lockedNow();
    if (s.locked) SetTimer(s.window,Unlock,5000,nullptr);
    // Our settings window over a call or a film counts too. The garland itself never comes to the front.
    State::hook(s.hooks,EVENT_SYSTEM_FOREGROUND,EVENT_SYSTEM_FOREGROUND,0,0);
    State::hook(s.hooks,EVENT_SYSTEM_MOVESIZEEND,EVENT_SYSTEM_MOVESIZEEND);
    State::hook(s.hooks,EVENT_SYSTEM_MINIMIZESTART,EVENT_SYSTEM_MINIMIZEEND);
    State::hook(s.hooks,EVENT_OBJECT_CLOAKED,EVENT_OBJECT_UNCLOAKED);
}
VisibilityWatch::~VisibilityWatch() {
    State& s = *state_;
    State::current = nullptr;
    State::unhook(s.hooks);
    State::unhook(s.close);
    for (HPOWERNOTIFY p : s.power) UnregisterPowerSettingNotification(p);
    if (s.session) WTSUnRegisterSessionNotification(s.window);
    for (UINT_PTR id : {Settle,Recheck,Pause,Unlock}) KillTimer(s.window,id);
}

bool VisibilityWatch::message(UINT m, WPARAM w, LPARAM l, LRESULT& result) {
    State& s = *state_;
    switch (m) {
    case WM_TIMER:
        switch (w) {
        case Settle: KillTimer(s.window,Settle); s.settling = false; break;
        case Recheck: break;
        case Pause: updated(); break; // too early after a clock change: wait for the rest
        case Unlock:
            if (lockedNow()) { result = 0; return true; }
            KillTimer(s.window,Unlock);
            s.locked = false;
            break;
        default: return false;
        }
        s.ask();
        result = 0;
        return true;
    case WM_WTSSESSION_CHANGE:
        switch (w) {
        case WTS_SESSION_LOCK: s.locked = true; break;
        case WTS_SESSION_UNLOCK: case WTS_SESSION_LOGON: s.locked = false; break;
        case WTS_CONSOLE_CONNECT: case WTS_REMOTE_CONNECT: s.detached = false; break;
        case WTS_CONSOLE_DISCONNECT: case WTS_REMOTE_DISCONNECT: s.detached = true; break;
        default: return false;
        }
        KillTimer(s.window,Unlock); // from now on Windows tells us itself
        s.ask();
        return false;
    case WM_POWERBROADCAST:
        if (w == PBT_APMSUSPEND) s.asleep = true;
        else if (w == PBT_APMRESUMEAUTOMATIC || w == PBT_APMRESUMESUSPEND) { s.asleep = false; updated(); }
        else if (w == PBT_POWERSETTINGCHANGE && l) {
            const auto& p = *reinterpret_cast<const POWERBROADCAST_SETTING*>(l);
            DWORD value = 0;
            if (p.DataLength >= sizeof(value)) std::memcpy(&value,p.Data,sizeof(value));
            if (p.PowerSetting == sessionDisplay) {
                s.displayOff = value == 0;
                if (value == 1) s.asleep = false;
            } else if (p.PowerSetting == energySaver) s.saver = value != 0;
        } else if (w != PBT_APMPOWERSTATUSCHANGE) return false;
        s.ask();
        return false;
    case msg::TestPower:
        s.testPower = unsigned(std::min<WPARAM>(w,255));
        s.ask();
        result = 1;
        return true;
    case WM_TIMECHANGE:
        updated();
        s.ask();
        return false;
    case WM_SETTINGCHANGE: case WM_DISPLAYCHANGE:
        s.settle();
        return false;
    }
    if (m == s.explorerStarted && m) s.settle();
    return false;
}

void VisibilityWatch::updated() {
    const Decision& d = host_.decision();
    const HWND window = host_.window();
    if (d.recheck) SetCoalescableTimer(window,Recheck,UINT(d.recheck),nullptr,ULONG(d.recheck/2));
    else KillTimer(window,Recheck);
    if (d.wakeAt) {
        const std::int64_t left = std::clamp<std::int64_t>(d.wakeAt-std::time(nullptr),0,86400);
        SetTimer(window,Pause,UINT(left*1000+200),nullptr);
    } else KillTimer(window,Pause);
}

SystemState VisibilityWatch::read(std::span<const Rect> screens, std::span<const Rect> work) const {
    State& own = *state_;
    SystemState s;
    s.screens.assign(screens.begin(),screens.end());
    s.now = std::time(nullptr);
    s.displayOff = own.displayOff;
    s.asleep = own.asleep;
    s.locked = own.locked || own.detached;
    s.remote = GetSystemMetrics(SM_REMOTESESSION) != 0;
    SYSTEM_POWER_STATUS power{};
    if (GetSystemPowerStatus(&power)) {
        s.onBattery = power.ACLineStatus == 0;
        s.energySaver = power.SystemStatusFlag == 1;
        const bool battery = power.BatteryFlag == 255 || !(power.BatteryFlag & 128); // 128: there is none
        if (battery && power.BatteryLifePercent <= 100) s.batteryPercent = power.BatteryLifePercent;
    }
    if (own.testPower < 255) {
        s.onBattery = own.testPower <= 100;
        s.batteryPercent = int(std::min(own.testPower,100u));
        // Synthetic power is available only in the isolated test profile.
        s.energySaver = false;
    } else {
        s.energySaver = s.energySaver || own.saver;
    }
    BOOL on = TRUE;
    if (SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&on,0)) s.animations = on;
    const Settings& settings = host_.settings();
    s.callInFront = settings.hideOnCalls && callInFront(GetForegroundWindow());
    if ((!settings.hideInFullScreen && !(settings.edges & EdgeTop)) || !settings.enabled || settings.hiddenUntil > s.now
        || s.locked || s.asleep || s.displayOff || screens.empty()) {
        own.follow({});
        return s;
    }
    s.work.assign(work.begin(),work.end());
    if (work.empty()) for (const Rect& r : screens) {
        const RECT bounds{r.x,r.y,r.right(),r.bottom()};
        MONITORINFO info{};
        info.cbSize = sizeof(info);
        s.work.push_back(GetMonitorInfoW(MonitorFromRect(&bounds,MONITOR_DEFAULTTONEAREST),&info) ? rect(info.rcWork) : r);
    }
    Found found;
    found.front = GetForegroundWindow();
    EnumWindows(collect,reinterpret_cast<LPARAM>(&found)); // from the top one down
    std::vector<DWORD> threads;
    for (std::size_t i = 0; i < found.windows.size() && threads.size() < 16; ++i) {
        const WindowInfo& w = found.windows[i];
        if (w.desktop || w.shell || w.clickThrough) continue;
        if (w.foreground || std::ranges::any_of(screens,[&](const Rect& r) { return covers(w.frame,r); }))
            if (const DWORD t = GetWindowThreadProcessId(found.handles[i],nullptr)) threads.push_back(t);
    }
    own.follow(std::move(threads));
    s.windows = std::move(found.windows);
    return s;
}
}
