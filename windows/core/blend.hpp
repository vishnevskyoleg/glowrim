#pragma once
// Puts one frame of one panel together: glow, needles, embers, cores, dimming near the cursor.
// Runs 10 to 15 times a second, so it must be fast and must not allocate.
#include "core/canvas.hpp"

namespace glow {
struct Hover {
    double x = 0, y = 0;   // cursor, relative to the panel
    double strength = 0;   // 0 off, 1 fully dimmed; the caller fades it
    double scale = 1;      // DPI / 96
    bool operator==(const Hover&) const = default;
};
// Opacity at a distance along the edge, in 1/96 inch units: 0.25 near the cursor, 1 from 150 on (HoverMask).
double hoverOpacity(double distance);
// Fades strength to 1 in 0.2 s near the garland and back to 0 in 0.35 s, 0.6 s after the cursor left.
class HoverFade {
public:
    double update(bool close, double t);
private:
    double value_ = 0, last_ = -1, left_ = -1e9;
};

class Blender {
public:
    // The canvas must outlive the blender. Panel is an index in Canvas::panels.
    Blender(const Canvas& canvas, int panel);
    // Draws into out (panel width x height, premultiplied BGRA, top-down, no padding) and returns the
    // changed rectangle, empty when nothing changed. Arrays are indexed like Layout::lamps and buckets
    // and are already multiplied by the brightness setting.
    Rect draw(std::span<Pixel> out, std::span<const float> lamps, std::span<const float> buckets, const Hover& hover);
    // The next draw repaints the whole panel.
    void invalidate() { full_ = true; }
private:
    const Canvas* canvas_;
    int panel_;
    bool full_ = true;
    std::vector<float> lastLamps_, lastBuckets_;
    Hover lastHover_;
};
}
