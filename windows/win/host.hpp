#pragma once
// The contract between the main loop and the Win32 modules. One UI thread, no other threads.
#include "core/settings.hpp"
#include "core/visibility.hpp"
#include <windows.h>
#include <objbase.h>
#include <optional>
#include <shellapi.h>

namespace glow {
inline constexpr wchar_t windowClass[] = L"Glowrim.Main"; // the hidden owner window
inline constexpr wchar_t overlayClass[] = L"Glowrim.Overlay";

// Private messages of the owner window. Other processes may send Control and Query.
namespace msg {
enum : UINT {
    Tray = WM_APP + 1,       // ui: from the tray icon
    Control = WM_APP + 2,    // wParam Command, lParam its number, answer 1
    Query = WM_APP + 3,      // wParam Status, answer is a number
    Displays = WM_APP + 4,   // app: read displays again; displays posts it after its own delay
    Visibility = WM_APP + 5, // app: decide again; visibility posts it
    // displays: wParam 1 to 3 cuts the display into so many, 4 is one 4K display at 200%, 0 the real ones.
    // Answer 1. Only with --profile.
    TestDisplays = WM_APP + 31,
    // app: how the snow goes to Windows on 4K. wParam 0 whole, 1 in parts, 2 the program decides.
    // 3: the frame rate believes that a frame costs lParam microseconds, 0 the real cost. Answer 1. Only with --profile.
    TestSnow = WM_APP + 33,
};
}
// Timer ids of the owner window. A module uses only its own range.
namespace timer { enum : UINT_PTR { App = 100, Displays = 200, Visibility = 300, Settings = 400, Ui = 500 }; }

enum class Command : UINT { None = 0, Steady, Twinkle, Hide, Exit, Show, Settings, Toggle,
                            PauseHour, PauseMorning, ReloadSettings,
                            SetModel, SetMode, // lParam is the number of the model or mode
                            Freeze,            // tests: lParam 1 stops the light at one moment, 0 lets it go
                            CalmHour };        // Breathe for an hour, once more: back
// Show, Hide: lParam 1 lights the lamps one after another or puts them out so. For the switch in the window.
// Answers for tests. State: 1 steady, 2 any animated mode, 3 all displays hidden.
enum class Status : UINT { State = 0, Frames, Skipped, Overlays, Lamps, Model, Mode, Reason, Screens, Ticking,
                           ShownMode, LightBackdrop, Eco,
                           SnowFrames, SnowRate, // Frames counts the lights, the snow has its own number
                           SnowSent, SnowParts, SnowCost }; // KB given to Windows in all, rectangles and microseconds of the last frame

// Implemented by App. Modules get a reference and never see each other.
struct Host {
    virtual ~Host() = default;
    virtual HINSTANCE instance() const = 0;
    virtual HWND window() const = 0;
    virtual const Settings& settings() const = 0;
    // Validates, shows the result at once and saves it a moment later.
    virtual void change(const Settings& next) = 0;
    virtual void command(Command c, LPARAM number = 0) = 0;
    virtual const Decision& decision() const = 0;
    virtual Language language() const = 0; // never Auto
    // False after the settings file refused a write twice. Glowrim keeps trying.
    virtual bool saved() const { return true; }
    // The work area of a display where the garland is lit, the main one if possible. Empty: nowhere.
    virtual Rect litDisplay() const { return {}; }

    // Shows a model or a mode without saving it, stronger than the calm light. Nothing: back to the settings.
    virtual void preview(std::optional<Model> model, std::optional<Mode> mode) = 0;
};

// Every module may look at the owner's messages. True: handled, use result, stop.
struct Module {
    virtual ~Module() = default;
    virtual bool message(UINT, WPARAM, LPARAM, LRESULT&) { return false; }
    // The settings, the decision or the language changed.
    virtual void updated() {}
};
double seconds(); // monotonic clock
std::wstring wide(std::string_view utf8);
std::string clockTime(std::int64_t unix); // "16:30" the way the person set it in Windows
}
