#pragma once
// Quiet moments: a call program in front, typing, "Calmer for an hour", and the automatic backdrop.
#include "core/settings.hpp"
#include <optional>

namespace glow {
// By the program file of the window in front. A call in a browser cannot be told from any other page.
bool callProgram(std::wstring_view path);

inline constexpr std::int64_t calmHour = 3600; // seconds, "Calmer for an hour"
// Which light to show now: the chosen one, or Breathe while it should be calm.
Mode shownMode(const Settings& settings, std::int64_t now, bool typing);

// Automatic backdrop follows the app theme of Windows. No value in the registry means the light theme.
bool lightBackdrop(Backdrop backdrop, std::optional<std::uint32_t> appsUseLightTheme);

// "Calmer while I type" without looking at the keyboard. Windows only tells when the last input of any
// kind was. New input while the pointer stands still is taken for typing. A wheel turned with a still
// mouse looks the same, that is the price for not reading keys.
class Typing {
public:
    // Once a second. lastInput and now are milliseconds since the start of Windows, both wrap around.
    // Returns true when typing() has changed.
    bool sample(std::uint32_t lastInput, std::uint32_t now, int x, int y);
    void reset() { *this = {}; }
    bool typing() const { return typing_; }
private:
    bool known_ = false, typing_ = false, busy_ = false;
    std::uint32_t input_ = 0, key_ = 0, since_ = 0, last_ = 0;
    int x_ = 0, y_ = 0;
};
}
