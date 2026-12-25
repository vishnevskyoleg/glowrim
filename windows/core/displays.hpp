#pragma once
// Which displays get a garland and what has to be rebuilt after a change.
#include "core/layout.hpp"

namespace glow {
// Sets ScreenSpec::index from the Windows display number. Windows lists displays in an order that
// depends on which one is the main one; the number stays, so the other garlands stay too.
void number(std::vector<ScreenSpec>& all);
// Displays with a garland, in ScreenSpec::index order. Broken, tiny and mirrored ones are skipped.
// If Windows names no main display, the first one takes its place.
std::vector<ScreenSpec> chooseScreens(std::vector<ScreenSpec> all, bool allDisplays);
struct ScreenChange {
    std::vector<std::pair<int,int>> keep; // old index, new index: nothing changed
    std::vector<int> remove, add;         // positions in the old and new lists
};
ScreenChange compare(std::span<const ScreenSpec> before, std::span<const ScreenSpec> after);

// Windows reports one change of displays with many messages. Waits until they end, but not forever.
class Settle {
public:
    double event(double t); // seconds to wait from now
    void done() { first_ = -1; }
private:
    double first_ = -1;
};
}
