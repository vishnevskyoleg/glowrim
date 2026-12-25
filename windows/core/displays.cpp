#include "core/displays.hpp"

namespace glow {
std::vector<ScreenSpec> chooseScreens(std::vector<ScreenSpec> all, bool allDisplays) {
    std::erase_if(all,[&](const ScreenSpec& s) { return s.work.w < 320 || s.work.h < 240 || (!allDisplays && !s.primary); });
    std::ranges::sort(all,{},&ScreenSpec::index);
    return all;
}
ScreenChange compare(std::span<const ScreenSpec> before, std::span<const ScreenSpec> after) {
    ScreenChange out;
    std::vector<bool> used(after.size());
    for (std::size_t i = 0; i < before.size(); ++i) {
        bool found = false;
        for (std::size_t j = 0; j < after.size() && !found; ++j) if (!used[j] && before[i] == after[j]) {
            used[j] = found = true;
            out.keep.push_back({int(i),int(j)});
        }
        if (!found) out.remove.push_back(int(i));
    }
    for (std::size_t j = 0; j < after.size(); ++j) if (!used[j]) out.add.push_back(int(j));
    return out;
}
}
