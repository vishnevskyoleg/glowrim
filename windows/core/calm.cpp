#include "core/calm.hpp"
#include <cstdlib>

namespace glow {
bool callProgram(std::wstring_view path) {
    // The same programs as on Mac. Teams has three names: the new one, the old one and the one built into Windows 11.
    // Webex has two: the meeting window and the app.
    static constexpr std::wstring_view names[] = {L"zoom.exe", L"ms-teams.exe", L"teams.exe", L"msteams.exe", L"atmgr.exe", L"ciscocollabhost.exe"};
    if (const auto slash = path.find_last_of(L"\\/"); slash != path.npos) path.remove_prefix(slash+1);
    return std::ranges::any_of(names,[&](std::wstring_view name) {
        return std::ranges::equal(name,path,{},{},[](wchar_t c) { return c >= L'A' && c <= L'Z' ? wchar_t(c+32) : c; });
    });
}

Mode shownMode(const Settings& s, std::int64_t now, bool typing) {
    return s.calmUntil > now || (s.calmWhileTyping && typing) ? Mode::Breathe : s.mode;
}

bool lightBackdrop(Backdrop backdrop, std::optional<std::uint32_t> apps) {
    return backdrop == Backdrop::Light || (backdrop == Backdrop::Auto && apps.value_or(1) != 0);
}

// The times are those of checkTyping on Mac: 3 s of typing calm the light, 10 s of silence bring it back.
bool Typing::sample(std::uint32_t input, std::uint32_t now, int x, int y) {
    const bool before = typing_;
    // After sleep or a long stop the old picture means nothing.
    if (!known_ || now-last_ > 5000) {
        *this = {};
        known_ = true;
        key_ = now-60000;
    } else if (input != input_ && std::abs(x-x_) <= 3 && std::abs(y-y_) <= 3) {
        key_ = input; // the desk shakes a little under the hands, that is not the mouse
    }
    input_ = input; last_ = now; x_ = x; y_ = y;
    const std::uint32_t idle = now-key_;
    if (idle < 1500) {
        if (!busy_) { busy_ = true; since_ = key_; }
        if (key_-since_ >= 3000) typing_ = true;
    } else if (idle >= 10000) busy_ = typing_ = false;
    else if (!typing_) busy_ = false;
    return typing_ != before;
}
}
