#pragma once
#include "types.hpp"

namespace glow {
struct Hotkey {
    unsigned modifiers = 0x0001 | 0x0002; // MOD_ALT | MOD_CONTROL
    unsigned key = 'G';                   // virtual key, 0 turns the shortcut off
    bool operator==(const Hotkey&) const = default;
};

struct Settings {
    Model model = Model::Spruce;
    Mode mode = Mode::Twinkle;
    double brightness = .85;              // 0.3 to 1
    Thickness thickness = Thickness::Medium;
    Speed speed = Speed::Normal;
    unsigned edges = EdgeAll;             // at least one Edge bit
    bool allDisplays = true;              // false: only the main one
    Backdrop backdrop = Backdrop::Dark;   // as on Mac
    bool dimAtCursor = true;
    bool hideInFullScreen = true;
    Language language = Language::Auto;
    bool autostart = false;               // what the person chose; the Run key is in win/store
    Hotkey hotkey;
    bool enabled = true;                  // the main switch
    std::int64_t hiddenUntil = 0;         // Unix seconds, 0 is not paused
    bool welcomed = false;                // the first start window was shown
    bool operator==(const Settings&) const = default;
};

// Puts every field back into its allowed range.
Settings validate(Settings s);

struct ParseResult { Settings settings; bool ok = false, newer = false; };
std::string serialize(const Settings& s);
// Never throws. Unknown fields are ignored, wrong values become defaults. ok is false for a broken file.
ParseResult parse(std::string_view text);
}
