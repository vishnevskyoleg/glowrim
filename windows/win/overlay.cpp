#include "win/overlay.hpp"
#include <cmath>
#include <shellscalingapi.h>
#include <stdexcept>

namespace glow {
Overlay::Overlay(HINSTANCE instance, HWND owner, Rect rect) : rect_(rect) {
    static const ATOM registered = [&] {
        WNDCLASSW wc{};
        wc.hInstance = instance;
        wc.lpfnWndProc = DefWindowProcW;
        wc.lpszClassName = overlayClass;
        return RegisterClassW(&wc);
    }();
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
}
Overlay::~Overlay() {
    if (window_) DestroyWindow(window_);
    if (old_) SelectObject(dc_,old_);
    if (bitmap_) DeleteObject(bitmap_);
    if (dc_) DeleteDC(dc_);
}
bool Overlay::present(Rect dirty, double opacity) {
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
    if (visible) SetWindowPos(window_,HWND_TOPMOST,0,0,0,0,SWP_SHOWWINDOW|SWP_NOACTIVATE|SWP_NOMOVE|SWP_NOSIZE|SWP_NOOWNERZORDER);
    else ShowWindow(window_,SW_HIDE);
}

DisplayWatch::DisplayWatch(Host& host) : host_(host) {}
DisplayWatch::~DisplayWatch() { KillTimer(host_.window(),timer::Displays); }
// STUB (displays): no automatic taskbar tracking.
bool DisplayWatch::message(UINT m, WPARAM w, LPARAM, LRESULT& result) {
    if (m == WM_DISPLAYCHANGE || m == WM_DPICHANGED || (m == WM_SETTINGCHANGE && w == SPI_SETWORKAREA)) {
        SetTimer(host_.window(),timer::Displays,300,nullptr);
        return false;
    }
    if (m == WM_TIMER && w == timer::Displays) {
        KillTimer(host_.window(),timer::Displays);
        PostMessageW(host_.window(),msg::Displays,0,0);
        result = 0;
        return true;
    }
    return false;
}
std::vector<ScreenSpec> DisplayWatch::read() const {
    std::vector<ScreenSpec> out;
    EnumDisplayMonitors(nullptr,nullptr,[](HMONITOR monitor,HDC,LPRECT,LPARAM data) -> BOOL {
        auto& list = *reinterpret_cast<std::vector<ScreenSpec>*>(data);
        MONITORINFOEXW info{};
        info.cbSize = sizeof(info);
        if (!GetMonitorInfoW(monitor,&info)) return TRUE;
        auto rect = [](RECT r) { return Rect{int(r.left),int(r.top),int(r.right-r.left),int(r.bottom-r.top)}; };
        UINT dx = 96, dy = 96;
        GetDpiForMonitor(monitor,MDT_EFFECTIVE_DPI,&dx,&dy);
        list.push_back({rect(info.rcMonitor),rect(info.rcWork),dx/96.,int(list.size()),
                        (info.dwFlags & MONITORINFOF_PRIMARY) != 0,info.szDevice});
        return TRUE;
    },reinterpret_cast<LPARAM>(&out));
    return out;
}
}
