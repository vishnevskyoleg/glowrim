#pragma once
// Cuts the changes of one frame into a few rectangles that do not touch each other.
#include "core/types.hpp"

namespace glow {
class Parts {
public:
    // changed is reordered. Every rectangle of it lies whole in exactly one part, so Windows may show the window
    // between two parts and still never shows a half of a flake. A cut has to save at least so many pixels.
    std::span<const Rect> split(std::span<Rect> changed, std::size_t most, std::int64_t saving);
private:
    struct Group {
        std::size_t from, to;
        std::int64_t gain = 0; // pixels saved by the best cut
        std::size_t at = 0;
        bool down = false;     // the cut goes between rows
    };
    void look(std::span<Rect> all, Group& group);
    std::vector<Group> groups_;
    std::vector<Rect> after_, parts_;
};
}
