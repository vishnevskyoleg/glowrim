#pragma once
// The settings file and the autostart entry.
#include "core/settings.hpp"
#include <filesystem>
#include <windows.h>

namespace glow {
// The EXE was started right from a ZIP or another temporary folder that Windows empties.
bool fromTemporaryFolder();

class Store {
public:
    // Empty: %LOCALAPPDATA%\Glowrim. A test passes its own folder and never touches the Run key.
    explicit Store(std::filesystem::path profile);
    ~Store();
    Settings load();                  // never throws; keeps a broken file next to the new one
    bool save(const Settings& s);     // atomic; false if the disk refused
    bool setAutostart(bool on);       // HKCU Run with --background; false if Windows refused
    bool autostart() const;           // what the registry says now
    const std::filesystem::path& folder() const { return folder_; }
private:
    struct State;
    std::filesystem::path folder_;
    bool test_;
    std::unique_ptr<State> state_;
};
}
