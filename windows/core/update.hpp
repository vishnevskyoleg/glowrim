#pragma once
// "Check for updates": what GitHub answered and what to tell the person. No network here.
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace glow {
// "0.10.0" is newer than "0.9". Only digits and dots count: "1.0.2-rc1" is never offered.
bool newer(std::string_view a, std::string_view b);

// What came back from the network.
struct Answer {
    int status = 0;       // 0: no answer, or it is too long
    std::string text;
    bool offline = false; // the PC has no way to GitHub: no network, no such address, the connection broke
    std::optional<std::int64_t> remaining, retryAfter, reset; // x-ratelimit-remaining, retry-after, x-ratelimit-reset
};
// The three ways to fail are told apart as on Mac.
struct Update {
    enum Kind { Broken, Offline, Limited, Latest, Available } kind = Broken;
    std::string version;    // of the newest release for Windows
    std::string page;       // where to download it
    std::int64_t until = 0; // Limited: Unix seconds, 0 if GitHub did not say or it is more than a day away
};
// answer.text is the list from GitHub, all releases of both systems. Those for Windows have tags "windows-v0.2.0".
// The Mac app looks at releases/latest, which has only the Mac version.
Update findUpdate(const Answer& answer, std::string_view current, std::int64_t now);

struct UpdateText { std::string title, details, open; }; // open is empty: nothing to open
// time is u.until as the clock of this PC shows it, empty if it is not known.
UpdateText updateText(const Update& u, std::string_view current, bool russian, const std::string& time = {});
extern const char* const notNow[2]; // English, Russian

inline constexpr char releasesPage[] = "https://github.com/vishnevskyoleg/glowrim/releases";
}
