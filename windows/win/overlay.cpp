#include "win/overlay.hpp"
#include <cmath>
#include <shellscalingapi.h>
#include <stdexcept>

namespace glow {
namespace {
// The lowest taskbar that is above normal windows, one per display. An auto-hidden taskbar slides
// over the garland, as the Dock does on Mac.
HWND taskbar() {
    HWND found = nullptr;
    EnumWindows([](HWND window, LPARAM data) -> BOOL {
        wchar_t name[32]{};
        if ((GetWindowLongPtrW(window,GWL_EXSTYLE) & WS_EX_TOPMOST) && IsWindowVisible(window) &&
            GetClassNameW(window,name,ARRAYSIZE(name)) &&
            (!lstrcmpW(name,L"Shell_TrayWnd") || !lstrcmpW(name,L"Shell_SecondaryTrayWnd")))
            *reinterpret_cast<HWND*>(data) = window; // from top to bottom, the last one wins
        return TRUE;
    },reinterpret_cast<LPARAM>(&found));
    return found;
}
}

LRESULT CALLBACK Overlay::proc(HWND window, UINT m, WPARAM w, LPARAM l) noexcept {
    auto self = reinterpret_cast<Overlay*>(GetWindowLongPtrW(window,GWLP_USERDATA));
    if (self) switch (m) {
    case WM_WINDOWPOSCHANGING: {
        // Windows moves windows from a lost display to another one. The garland is rebuilt instead.
        auto& p = *reinterpret_cast<WINDOWPOS*>(l);
        if (!(p.flags & SWP_NOMOVE)) { p.x = self->rect_.x; p.y = self->rect_.y; }
        if (!(p.flags & SWP_NOSIZE)) { p.cx = self->rect_.w; p.cy = self->rect_.h; }
        return 0;
    }
    case WM_DISPLAYCHANGE:
    case WM_DWMCOMPOSITIONCHANGED:
        self->alpha_ = -1; // send the whole picture again, the owner hears these two itself
        return 0;
    case WM_DPICHANGED:    // but not about the scale of a display it is not on
        self->alpha_ = -1;
        SendMessageW(GetWindow(window,GW_OWNER),m,w,l);
        return 0;
    case WM_NCHITTEST: return HTTRANSPARENT;
    case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
    }
    return DefWindowProcW(window,m,w,l);
}

Overlay::Overlay(HINSTANCE instance, HWND owner, Rect rect) : rect_(rect) {
    static const ATOM registered = [&] {
        WNDCLASSW wc{};
        wc.hInstance = instance;
        wc.lpfnWndProc = proc;
        wc.lpszClassName = overlayClass;
        return RegisterClassW(&wc);
    }();
    if (rect.empty()) throw std::runtime_error("empty overlay");
    BITMAPINFO info{};
    info.bmiHeader = {sizeof(BITMAPINFOHEADER),rect.w,-rect.h,1,32,BI_RGB,0,0,0,0,0};
    void* data = nullptr;
    dc_ = CreateCompatibleDC(nullptr);
    if (dc_) bitmap_ = CreateDIBSection(dc_,&info,DIB_RGB_COLORS,&data,nullptr,0);
    if (bitmap_) old_ = SelectObject(dc_,bitmap_);
    pixels_ = static_cast<Pixel*>(data);
    if (registered && old_) window_ = CreateWindowExW(WS_EX_LAYERED|WS_EX_TRANSPARENT|WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW|WS_EX_TOPMOST,
        overlayClass,L"",WS_POPUP,rect.x,rect.y,rect.w,rect.h,owner,nullptr,instance,nullptr);
    if (!window_) {
        if (old_) SelectObject(dc_,old_);
        if (bitmap_) DeleteObject(bitmap_);
        if (dc_) DeleteDC(dc_);
        throw std::runtime_error("no overlay window");
    }
    SetWindowLongPtrW(window_,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(this));
}
Overlay::~Overlay() {
    SetWindowLongPtrW(window_,GWLP_USERDATA,0);
    DestroyWindow(window_);
    if (old_) SelectObject(dc_,old_);
    if (bitmap_) DeleteObject(bitmap_);
    if (dc_) DeleteDC(dc_);
}
bool Overlay::present(Rect dirty, double opacity) {
    dirty = intersect(dirty,{0,0,rect_.w,rect_.h});
    const int alpha = int(std::lround(std::clamp(opacity,0.,1.)*255));
    if (dirty.empty() && alpha == alpha_) return true;
    POINT at{rect_.x,rect_.y}, zero{};
    SIZE size{rect_.w,rect_.h};
    BLENDFUNCTION blend{AC_SRC_OVER,0,BYTE(alpha),AC_SRC_ALPHA};
    RECT part{dirty.x,dirty.y,dirty.right(),dirty.bottom()};
    UPDATELAYEREDWINDOWINFO info{};
    info.cbSize = sizeof(info);
    info.pptDst = &at; info.psize = &size; info.hdcSrc = dc_; info.pptSrc = &zero;
    info.pblend = &blend; info.dwFlags = ULW_ALPHA;
    info.prcDirty = alpha == alpha_ ? &part : nullptr;
    GdiFlush();
    if (!UpdateLayeredWindowIndirect(window_,&info)) { alpha_ = -1; return false; }
    alpha_ = alpha;
    return true;
}
void Overlay::show(bool visible) {
    visible_ = visible;
    if (!visible) { ShowWindow(window_,SW_HIDE); return; }
    constexpr UINT flags = SWP_SHOWWINDOW|SWP_NOACTIVATE|SWP_NOMOVE|SWP_NOSIZE|SWP_NOOWNERZORDER;
    const HWND bar = taskbar();
    // The taskbar may step down between the two calls and take the garland with it.
    if (!bar || !SetWindowPos(window_,bar,0,0,0,0,flags) || !(GetWindowLongPtrW(window_,GWL_EXSTYLE) & WS_EX_TOPMOST))
        SetWindowPos(window_,HWND_TOPMOST,0,0,0,0,flags);
}

namespace {
constexpr UINT_PTR firstLook = timer::Displays, secondLook = timer::Displays+1;
}
DisplayWatch::DisplayWatch(Host& host) : host_(host), taskbarCreated_(RegisterWindowMessageW(L"TaskbarCreated")) {}
DisplayWatch::~DisplayWatch() {
    KillTimer(host_.window(),firstLook);
    KillTimer(host_.window(),secondLook);
}
bool DisplayWatch::message(UINT m, WPARAM w, LPARAM, LRESULT& result) {
    // Any WM_SETTINGCHANGE counts: a new scale or taskbar comes with different codes.
    // Reading the displays again is cheap, and nothing happens when they are the same.
    if (m == WM_DISPLAYCHANGE || m == WM_DPICHANGED || m == WM_DWMCOMPOSITIONCHANGED || m == WM_SETTINGCHANGE || m == WM_WTSSESSION_CHANGE ||
        (m == WM_POWERBROADCAST && (w == PBT_APMRESUMEAUTOMATIC || w == PBT_APMRESUMESUSPEND)) ||
        (taskbarCreated_ && m == taskbarCreated_)) {
        SetTimer(host_.window(),firstLook,UINT(settle_.event(seconds())*1000),nullptr);
        return false;
    }
    if (m != WM_TIMER || (w != firstLook && w != secondLook)) return false;
    KillTimer(host_.window(),w);
    if (w == firstLook) {
        settle_.done();
        // Explorer may move the taskbar a moment after the display has changed.
        SetTimer(host_.window(),secondLook,2000,nullptr);
    }
    PostMessageW(host_.window(),msg::Displays,0,0);
    result = 0;
    return true;
}
namespace {
struct MonitorName { std::wstring device, path, name; bool builtin; };
std::vector<MonitorName> monitorNames() {
    std::vector<DISPLAYCONFIG_PATH_INFO> paths;
    std::vector<DISPLAYCONFIG_MODE_INFO> modes;
    LONG result = ERROR_INSUFFICIENT_BUFFER;
    // A display may appear between the two calls.
    for (int i = 0; i < 3 && result == ERROR_INSUFFICIENT_BUFFER; ++i) {
        UINT32 p = 0, m = 0;
        if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS,&p,&m) != ERROR_SUCCESS) return {};
        paths.resize(p);
        modes.resize(m);
        result = QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS,&p,paths.data(),&m,modes.data(),nullptr);
        if (result == ERROR_SUCCESS) paths.resize(p);
    }
    if (result != ERROR_SUCCESS) return {};
    std::vector<MonitorName> out;
    for (const auto& p : paths) {
        DISPLAYCONFIG_SOURCE_DEVICE_NAME source{};
        source.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME,sizeof(source),p.sourceInfo.adapterId,p.sourceInfo.id};
        DISPLAYCONFIG_TARGET_DEVICE_NAME target{};
        target.header = {DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME,sizeof(target),p.targetInfo.adapterId,p.targetInfo.id};
        if (DisplayConfigGetDeviceInfo(&source.header) || DisplayConfigGetDeviceInfo(&target.header)) continue;
        const auto kind = target.outputTechnology;
        out.push_back({source.viewGdiDeviceName,target.monitorDevicePath,target.monitorFriendlyDeviceName,
            kind == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_INTERNAL || kind == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_LVDS ||
            kind == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_DISPLAYPORT_EMBEDDED || kind == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_UDI_EMBEDDED});
    }
    return out;
}
}
std::vector<ScreenSpec> DisplayWatch::read() const {
    std::vector<ScreenSpec> out;
    EnumDisplayMonitors(nullptr,nullptr,[](HMONITOR monitor,HDC,LPRECT,LPARAM data) noexcept -> BOOL {
        auto& list = *reinterpret_cast<std::vector<ScreenSpec>*>(data);
        MONITORINFOEXW info{};
        info.cbSize = sizeof(info);
        if (!GetMonitorInfoW(monitor,&info)) return TRUE;
        auto rect = [](RECT r) { return Rect{int(r.left),int(r.top),int(r.right-r.left),int(r.bottom-r.top)}; };
        UINT dx = 96, dy = 96;
        if (FAILED(GetDpiForMonitor(monitor,MDT_EFFECTIVE_DPI,&dx,&dy)) || !dx) dx = 96;
        list.push_back({rect(info.rcMonitor),rect(info.rcWork),dx/96.,0,
                        (info.dwFlags & MONITORINFOF_PRIMARY) != 0,info.szDevice});
        return TRUE;
    },reinterpret_cast<LPARAM>(&out));
    const auto names = monitorNames();
    for (ScreenSpec& s : out) {
        // A repeated picture has two monitors on one display: the first one gives the name.
        const auto n = std::ranges::find(names,s.device,&MonitorName::device);
        if (n != names.end()) { s.name = n->name; s.builtin = n->builtin; }
        std::wstring path = n != names.end() ? n->path : std::wstring();
        DISPLAY_DEVICEW monitor{};
        monitor.cb = sizeof(monitor);
        if (path.empty() && EnumDisplayDevicesW(s.device.c_str(),0,&monitor,EDD_GET_DEVICE_INTERFACE_NAME)) path = monitor.DeviceID;
        s.id = screenId(path.empty() ? s.device : path);
    }
    number(out);
    return out;
}
}
