#pragma once
// Which displays get a garland and what has to be rebuilt after a change.
#include "core/layout.hpp"

namespace glow {
// Displays with a garland, in ScreenSpec::index order. Broken or tiny ones are skipped.
std::vector<ScreenSpec> chooseScreens(std::vector<ScreenSpec> all, bool allDisplays);
struct ScreenChange {
    std::vector<std::pair<int,int>> keep; // old index, new index: nothing changed
    std::vector<int> remove, add;         // positions in the old and new lists
};
ScreenChange compare(std::span<const ScreenSpec> before, std::span<const ScreenSpec> after);
}
