#pragma once
#include "core/types.hpp"

namespace glow {
// One continuous field in display pixels, independent of the garland strips.
class Snow {
public:
    Snow(int w, int h, double dpi, int index, int level, bool eco, const Image& atlas);
    // Returns the rectangle around everything that changed. The pixels must be those of the previous frame or empty.
    Rect draw(std::span<Pixel> pixels, double now);
    // The same changes flake by flake, may be reordered by the caller. Empty after the first frame, which is whole.
    std::span<Rect> changes() { return changes_; }
    void setEco(bool eco);
    std::size_t count() const { return active_; }
private:
    struct Flake {
        double x, y, speed, phase, spin, drift, alpha, size, extent;
        int tile;
        Rect last;
    };
    int w_, h_, maxAlpha_;
    std::size_t active_ = 0, drawn_ = 0;
    bool eco_ = false;
    double previous_ = -1, time_ = 0;
    Image atlas_;
    std::vector<Flake> flakes_;
    std::vector<Rect> changes_;
};
}
