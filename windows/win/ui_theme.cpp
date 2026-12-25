#include "win/ui_theme.hpp"
#include <cstring>
#include <dwmapi.h>
#include <stdexcept>
#include <uxtheme.h>

namespace glow {
namespace {
using Allow = BOOL (WINAPI*)(HWND, BOOL);
using Prefer = int (WINAPI*)(int);
using Flush = void (WINAPI*)();

bool knownWindows() {
    using Version = LONG (WINAPI*)(OSVERSIONINFOW*);
    const auto get = reinterpret_cast<Version>(reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"),"RtlGetVersion")));
    OSVERSIONINFOW v{};
    v.dwOSVersionInfoSize = sizeof(v);
    return get && !get(&v) && v.dwBuildNumber >= 18362; // before it the same numbers were other functions
}
template<class F> F themeCall(WORD number) {
    static const HMODULE module = knownWindows() ? GetModuleHandleW(L"uxtheme.dll") : nullptr;
    return module ? reinterpret_cast<F>(reinterpret_cast<void*>(GetProcAddress(module,MAKEINTRESOURCEA(number)))) : nullptr;
}
unsigned system(int index) {
    const COLORREF c = GetSysColor(index);
    return unsigned(GetRValue(c))<<16 | unsigned(GetGValue(c))<<8 | GetBValue(c);
}
}

Theme readTheme() {
    Theme t;
    HIGHCONTRASTW contrast{};
    contrast.cbSize = sizeof(contrast);
    if (SystemParametersInfoW(SPI_GETHIGHCONTRAST,sizeof(contrast),&contrast,0) && (contrast.dwFlags & HCF_HIGHCONTRASTON)) {
        t.contrast = true;
        t.back = t.card = t.hot = system(COLOR_WINDOW);
        t.stroke = t.text = t.secondary = t.error = system(COLOR_WINDOWTEXT);
        t.accent = system(COLOR_HIGHLIGHT);
        return t;
    }
    DWORD light = 1, size = sizeof(light);
    if (RegGetValueW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                     L"AppsUseLightTheme",RRF_RT_REG_DWORD,nullptr,&light,&size) == ERROR_SUCCESS && !light)
        t = {true,false,0x202020,0x2B2B2B,0x323232,0x454545,0xFFFFFF,0xC5C5C5,0x60CDFF,0xFF99A4};
    return t;
}

void allowDarkMode() {
    if (const auto prefer = themeCall<Prefer>(135)) prefer(1); // follow the Windows setting
    if (const auto refresh = themeCall<Flush>(104)) refresh(); // read that setting again
    if (const auto flush = themeCall<Flush>(136)) flush();
}
void themeWindow(HWND window, const Theme& theme) {
    const BOOL dark = theme.dark;
    DwmSetWindowAttribute(window,20,&dark,sizeof(dark)); // DWMWA_USE_IMMERSIVE_DARK_MODE
    if (const auto allow = themeCall<Allow>(133)) allow(window,dark);
    SetWindowTheme(window,theme.dark ? L"DarkMode_Explorer" : nullptr,nullptr);
}
void themeControl(HWND control, Kind kind, const Theme& theme) {
    if (const auto allow = themeCall<Allow>(133)) allow(control,theme.dark);
    const wchar_t* name = !theme.dark ? nullptr : kind == Kind::Combo ? L"DarkMode_CFD" : L"DarkMode_Explorer";
    SetWindowTheme(control,name,nullptr);
    COMBOBOXINFO info{};
    info.cbSize = sizeof(info);
    if (kind == Kind::Combo && GetComboBoxInfo(control,&info) && info.hwndList)
        SetWindowTheme(info.hwndList,theme.dark ? L"DarkMode_Explorer" : nullptr,nullptr);
}
double textScale() {
    DWORD percent = 100, size = sizeof(percent);
    if (RegGetValueW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Accessibility",L"TextScaleFactor",RRF_RT_REG_DWORD,
                     nullptr,&percent,&size) != ERROR_SUCCESS) return 1;
    return double(std::clamp<DWORD>(percent,100,225))/100;
}

namespace {
HBITMAP section(HDC dc, int w, int h, void** bits) {
    BITMAPINFO info{};
    info.bmiHeader.biSize = sizeof(info.bmiHeader);
    info.bmiHeader.biWidth = w;
    info.bmiHeader.biHeight = -h;
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    return CreateDIBSection(dc,&info,DIB_RGB_COLORS,bits,nullptr,0);
}
}
Bitmap::Bitmap(HDC like, int w, int h) : dc_(CreateCompatibleDC(like)), w_(w), h_(h) {
    if (dc_) bitmap_ = section(dc_,w,h,&bits_);
    if (!bitmap_) {
        if (dc_) DeleteDC(dc_);
        throw std::runtime_error("no bitmap");
    }
    old_ = SelectObject(dc_,bitmap_);
}
Bitmap::~Bitmap() {
    SelectObject(dc_,old_);
    DeleteObject(bitmap_);
    DeleteDC(dc_);
}
void Bitmap::write(const Image& image) {
    if (image.w == w_ && image.h == h_) std::memcpy(bits_,image.px.data(),image.px.size()*sizeof(Pixel));
}
HBITMAP bitmapFrom(const Image& image) {
    void* bits = nullptr;
    const HBITMAP b = image.w > 0 && image.h > 0 ? section(nullptr,image.w,image.h,&bits) : nullptr;
    if (b) std::memcpy(bits,image.px.data(),image.px.size()*sizeof(Pixel));
    return b;
}
}
