#pragma once
// Which displays get a garland and what has to be rebuilt after a change.
#include "core/layout.hpp"
#include "core/settings.hpp"

namespace glow {
// Sets ScreenSpec::index from the Windows display number. Windows lists displays in an order that
// depends on which one is the main one; the number stays, so the other garlands stay too.
void number(std::vector<ScreenSpec>& all);
// A name for the settings file from the device path of a monitor, \\?\DISPLAY#GSM5B08#5&1ca4a7f3&0&UID4352#{...}.
// It depends on the monitor and its socket, not on the order or the main display.
std::string screenId(std::wstring_view path);
// Usable displays in ScreenSpec::index order, ids made unique, exactly one is the main one.
// Broken, tiny and mirrored ones are skipped.
std::vector<ScreenSpec> tidyScreens(std::vector<ScreenSpec> all);
// Displays with a garland. In the Chosen mode an unknown display is lit. The sign hangs on the main one
// or, when that is dark, on the first one.
std::vector<ScreenSpec> chooseScreens(std::vector<ScreenSpec> all, const Settings& settings);

// For the settings window and the menu; all is what Host::screens returns.
bool screenLit(const Settings& settings, std::span<const ScreenSpec> all, std::string_view id);
// The person switched one display. The other connected ones stay as they look now, even in the All and Main modes.
Settings switchScreen(Settings settings, std::span<const ScreenSpec> all, std::string_view id, bool on);
// Names in the same order. Equal monitors get numbers from left to right, then from top to bottom.
std::vector<std::wstring> screenTitles(std::span<const ScreenSpec> all, bool russian);
struct ScreenChange {
    std::vector<std::pair<int,int>> keep; // old index, new index: nothing changed
    std::vector<int> remove, add;         // positions in the old and new lists
};
ScreenChange compare(std::span<const ScreenSpec> before, std::span<const ScreenSpec> after);

// Windows reports one change of displays with many messages. Waits until they end, but not forever.
class SettleWait {
public:
    double event(double t); // seconds to wait from now
    void done() { first_ = -1; }
private:
    double first_ = -1;
};
}
