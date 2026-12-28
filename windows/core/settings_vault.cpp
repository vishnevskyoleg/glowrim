#include "core/settings_vault.hpp"

namespace glow {
namespace {
// A pause lasts until the next morning at most. More means the clock was wrong when it began.
constexpr std::int64_t longestPause = 48*3600;
Settings settle(Settings s, std::int64_t now) {
    for (std::int64_t* until : {&s.hiddenUntil,&s.calmUntil}) if (*until <= now || *until > now+longestPause) *until = 0;
    return s;
}
}

Settings Vault::load(std::int64_t now) {
    rescue_ = Rescue::None;
    saved_.reset();
    original_.clear();
    const auto read = disk_.read(file,original_);
    if (read == Disk::Read::Ok) {
        const ParseResult r = parse(original_);
        if (r.ok) {
            saved_ = r.settings;
            result_ = r.newer ? Load::Newer : Load::Good;
            if (r.newer) rescue_ = Rescue::Newer;
            return settle(r.settings,now);
        }
        rescue_ = Rescue::Broken;
    } else if (read == Disk::Read::Failed) rescue_ = Rescue::Unreadable;
    // A power cut can leave the main file absent after rescue() moved it aside.

    std::string text;
    if (disk_.read(previous,text) == Disk::Read::Ok) {
        const ParseResult r = parse(text);
        if (r.ok) { result_ = Load::Restored; return settle(r.settings,now); }
    }
    result_ = read == Disk::Read::Missing ? Load::FirstRun : Load::Defaults;
    return {};
}

bool Vault::rescue() {
    if (rescue_ == Rescue::Broken && original_.empty()) return true;
    const std::string stem = rescue_ == Rescue::Newer ? "settings.newer-" : "settings.broken-";
    constexpr int last = 9;
    for (int i = 1; i <= last; ++i) {
        const std::string name = stem+std::to_string(i)+".json";
        std::string there;
        const auto read = disk_.read(name,there);
        if (rescue_ == Rescue::Unreadable) {
            if (read == Disk::Read::Missing) return disk_.rename(file,name);
            continue;
        }
        if (read == Disk::Read::Ok && there == original_) return true;
        // Nine copies are enough, the last one is reused.
        if (read == Disk::Read::Missing || i == last) return disk_.replace(name,original_);
    }
    return false;
}

bool Vault::save(const Settings& wanted) {
    const Settings s = validate(wanted);
    if (saved_ == s) return true;
    if (rescue_ != Rescue::None) {
        if (!rescue()) return false;
        rescue_ = Rescue::None;
        original_.clear(); // a rescued file must never become the previous good copy
    } else if (saved_ && !original_.empty() && disk_.replace(previous,original_)) {
        original_.clear();
    }
    // If both writes failed, keep the original for the next attempt.
    if (!disk_.replace(file,serialize(s))) return false;
    original_.clear();
    saved_ = s;
    return true;
}
}
