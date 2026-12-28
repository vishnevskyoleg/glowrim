#pragma once
// Click-through windows and the list of displays.
#include "core/displays.hpp"
#include "win/host.hpp"

namespace glow {
// One layered window over one panel. Never takes focus or clicks, not in Alt+Tab.
class Overlay {
public:
    // rect is in virtual desktop pixels. Throws std::runtime_error. Created hidden.
    Overlay(HINSTANCE instance, HWND owner, Rect rect, bool snow = false);
    ~Overlay();
    Overlay(const Overlay&) = delete;
    Overlay& operator=(const Overlay&) = delete;
    // The picture of the window. Draw here, then call present.
    std::span<Pixel> pixels() { return {pixels_,std::size_t(rect_.w)*std::size_t(rect_.h)}; }
    // Sends the changed rectangle to Windows. An empty rectangle only updates the opacity.
    // False means Windows refused and the whole window must be sent again later.
    bool present(Rect dirty, double opacity);
    // The same with several rectangles. Goes as one whole picture when the opacity changes.
    bool present(std::span<const Rect> parts, double opacity);
    double sent() const { return sent_; }         // bytes given to Windows so far
    std::size_t calls() const { return calls_; }  // in so many pieces
    void show(bool visible); // above normal windows and below the taskbar, without activation
    bool visible() const { return visible_; }
    Rect rect() const { return rect_; }
    HWND window() const { return window_; }
private:
    static LRESULT CALLBACK proc(HWND, UINT, WPARAM, LPARAM) noexcept;
    Rect rect_;
    HWND window_{};
    HDC dc_{};
    HBITMAP bitmap_{};
    HGDIOBJ old_{};
    Pixel* pixels_{};
    int alpha_ = -1;
    bool visible_ = false;
    double sent_ = 0;
    std::size_t calls_ = 0;
};

// Displays, DPI, taskbar. Waits for a burst of changes to end, then posts msg::Displays.
class DisplayWatch : public Module {
public:
    DisplayWatch(Host& host, bool test); // test: started with --profile
    ~DisplayWatch() override;
    bool message(UINT, WPARAM, LPARAM, LRESULT&) override;
    std::vector<ScreenSpec> read() const; // all displays, not filtered
    bool standIn() const { return parts_ > 0; } // msg::TestDisplays replaced the real displays
private:
    Host& host_;
    UINT taskbarCreated_;
    SettleWait settle_;
    bool test_;
    int parts_ = 0;
};
}
