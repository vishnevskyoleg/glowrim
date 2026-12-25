#pragma once
// "Check for updates": what GitHub answered and what to tell the person. No network here.
#include <string>
#include <string_view>

namespace glow {
// "0.10.0" is newer than "0.9". Only digits and dots count: "1.0.2-rc1" is never offered.
bool newer(std::string_view a, std::string_view b);

struct Update {
    enum Kind { Failed, Latest, Available } kind = Failed;
    std::string version; // of the newest release for Windows
    std::string page;    // where to download it
};
// answer is the list from GitHub, all releases of both systems. Those for Windows have tags "windows-v0.2.0".
// The Mac app looks at releases/latest, which has only the Mac version.
Update findUpdate(int status, std::string_view answer, std::string_view current);

struct UpdateText { std::string title, details, open; }; // open is empty: nothing to open
UpdateText updateText(const Update& u, std::string_view current, bool russian);
extern const char* const notNow[2]; // English, Russian

inline constexpr char releasesPage[] = "https://github.com/vishnevskyoleg/glowrim/releases";
}
