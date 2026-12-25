#pragma once
// Which displays get a garland and what has to be rebuilt after a change.
#include "core/layout.hpp"

namespace glow {
// Sets ScreenSpec::index from the Windows display number. Windows lists displays in an order that
// depends on which one is the main one; the number stays, so the other garlands stay too.
void number(std::vector<ScreenSpec>& all);
// Every usable display, in ScreenSpec::index order: all of them get the same garland.
// Broken, tiny and mirrored ones are skipped.
std::vector<ScreenSpec> tidyScreens(std::vector<ScreenSpec> all);
// Tests on a PC with one display: the display cut into 1, 2 or 3 of different sizes, as in tests/monitors.
// On 1920x1080 they are 1200x1080, 720x600 and 720x480. Each one keeps its place when the count changes.
std::vector<ScreenSpec> standIns(const ScreenSpec& real, int count);
// Where a new window is born, 100 x 100, before its scale and size are known: in the middle of the display.
// Born at the pointer near an edge it would lie mostly on the next display and stay there.
constexpr Rect birthplace(Rect work) { return {work.x+work.w/2-50,work.y+work.h/2-50,100,100}; }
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
