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
    // changed rectangle, empty when nothing changed. Only the changed parts are drawn, so out must keep
    // the previous frame; call invalidate() if it does not. Arrays are indexed like Layout::lamps and buckets
    // and are already multiplied by the brightness setting.
    Rect draw(std::span<Pixel> out, std::span<const float> lamps, std::span<const float> buckets, const Hover& hover);
    // The next draw repaints the whole panel.
    void invalidate() { full_ = true; }
private:
    const Canvas* canvas_;
    int panel_;
    // The panel is cut into tiles along its longer side. A tile is drawn again as a whole.
    struct Sprite { const Image* image; int x, y, draw; }; // draw is an index in PanelCanvas::lamps
    struct Tile { Rect rect; std::vector<int> buckets; std::vector<Sprite> sprites; bool dirty = true; };
    void mark(const Rect& r);
    void paint(std::span<Pixel> out, const Tile& tile, const Hover& hover) const;
    bool full_ = true, alongX_ = true;
    std::vector<Tile> tiles_;
    std::vector<std::uint8_t> lampLevel_, bucketLevel_; // last drawn, indexed like PanelCanvas
    std::vector<int> bucketPeak_; // largest alpha of the glow in the bucket
    Hover lastHover_;
};
}
