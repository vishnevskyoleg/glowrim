#pragma once
// Light, dark and high contrast looks of Windows 11 for the settings window and the menu.
#include "core/form.hpp"
#include <windows.h>
#include <commctrl.h>

namespace glow {
struct Theme {
    bool dark = false, contrast = false;
    // 0xRRGGBB, see colorref
    unsigned back = 0xF3F3F3, card = 0xFBFBFB, hot = 0xF0F0F0, stroke = 0xD6D6D6;
    unsigned text = 0x1A1A1A, secondary = 0x5D5D5D, accent = 0x005FB8, error = 0xC42B1C;
};
constexpr COLORREF colorref(unsigned rgb) { return RGB((rgb>>16)&255,(rgb>>8)&255,rgb&255); }
Theme readTheme();
// Dark popup menus and controls. Once at the start and again when Windows changes the theme.
// Windows has no documented call for this, so a missing one is ignored.
void allowDarkMode();
void themeWindow(HWND window, const Theme& theme);
void themeControl(HWND control, Kind kind, const Theme& theme);
double textScale(); // Settings, Accessibility, Text size: 1 to 2.25

// A 32-bit top-down bitmap selected into its own DC.
class Bitmap {
public:
    Bitmap(HDC like, int w, int h);
    ~Bitmap();
    Bitmap(const Bitmap&) = delete;
    Bitmap& operator=(const Bitmap&) = delete;
    HDC dc() const { return dc_; }
    void write(const Image& image);
private:
    HDC dc_{};
    HBITMAP bitmap_{};
    HGDIOBJ old_{};
    void* bits_{};
    int w_, h_;
};
HBITMAP bitmapFrom(const Image& image); // for a menu item, the caller deletes it
}
