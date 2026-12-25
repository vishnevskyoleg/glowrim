#pragma once
// The rules for loading and saving. Real file operations are in win/store, tests use a disk in memory.
#include "core/settings.hpp"
#include <optional>

namespace glow {
struct Disk {
    enum class Read { Ok, Missing, Failed };
    virtual ~Disk() = default;
    virtual Read read(std::string_view name, std::string& text) = 0;
    // All or nothing: after a failure or a power cut the old file is still whole.
    virtual bool replace(std::string_view name, std::string_view text) = 0;
    virtual bool rename(std::string_view from, std::string_view to) = 0; // never overwrites
};

class Vault {
public:
    static constexpr std::string_view file = "settings.json";
    static constexpr std::string_view previous = "settings.previous.json"; // the last good file of an earlier run

    enum class Load {
        Good,
        FirstRun,
        Newer,     // from a later Glowrim; its file is copied to settings.newer-N.json before the first change
        Restored,  // the file was broken or unreadable, settings.previous.json helped
        Defaults   // broken or unreadable, and there was no good earlier file
    };
    explicit Vault(Disk& disk) : disk_(disk) {}
    Settings load(std::int64_t now); // Unix seconds, for the pause
    Load result() const { return result_; }
    // Writes only a real change. False: nothing on the disk has changed for the worse, call again later.
    bool save(const Settings& s);
private:
    enum class Rescue { None, Broken, Newer, Unreadable };
    bool rescue();

    Disk& disk_;
    Load result_ = Load::FirstRun;
    Rescue rescue_ = Rescue::None;
    std::string original_;          // text of the file found by load
    std::optional<Settings> saved_; // what the file holds now
};
}
