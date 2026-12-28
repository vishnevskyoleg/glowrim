#pragma once
// The Windows side of core/calm.
#include "win/host.hpp"
#include "core/calm.hpp"

namespace glow {
// Zoom or Teams owns this window, normally GetForegroundWindow(). Only the name of the program file is read.
bool callInFront(HWND front);
bool lightBackdrop(Backdrop backdrop);

// For App: the light of shown() may have changed.
namespace msg { inline constexpr UINT Calm = WM_APP + 32; }

// Notices typing and the end of the calm hour. No hooks and no keys: GetLastInputInfo and the pointer.
class CalmWatch : public Module {
public:
    explicit CalmWatch(Host& host) : host_(host) {}
    ~CalmWatch() override;
    bool message(UINT, WPARAM, LPARAM, LRESULT&) override;
    void updated() override; // starts and stops the timers
    Mode shown() const;
    bool typing() const { return typing_.typing(); }
private:
    enum : UINT_PTR { Look = timer::Settings, HourEnd };
    Host& host_;
    Typing typing_;
    bool looking_ = false, hour_ = false;
};
}
