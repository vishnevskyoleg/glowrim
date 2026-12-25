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
    // Panel is an index in Canvas::panels. The pictures are not needed afterwards.
    Blender(const Canvas& canvas, int panel);
    // Draws into out (panel width x height, premultiplied BGRA, top-down, no padding) and returns the
    // changed rectangle, empty when nothing changed. Only the changed parts are drawn, so out must keep
    // the previous frame; call invalidate() if it does not. Arrays are indexed like Layout::lamps and buckets
    // and are already multiplied by the brightness setting.
    Rect draw(std::span<Pixel> out, std::span<const float> lamps, std::span<const float> buckets, const Hover& hover);
    // The next draw repaints the whole panel.
    void invalidate() { full_ = true; }
private:
    Rect size_;                         // of the panel, from 0, 0
    std::vector<int> bucketOf_, lampOf_; // PanelCanvas to the arrays of draw()
    std::vector<Pixel> pixels_;
    std::vector<std::uint8_t> shades_;
    // The panel is cut into blocks. A block is a stack of layers: glow, needles, embers, cores.
    // The visible part of every layer is copied in drawing order: at 4K the pictures take tens of
    // megabytes, more than a processor cache, and memory is read fast only in a row. Light of one hue,
    // most of the halos, is kept as one byte per pixel and a tint.
    struct Layer {
        std::uint32_t at;          // in pixels_ or shades_, w * h of them
        int source;                // index in levels_
        std::uint16_t tint[4];     // the color of shade 255, 65535 is one; no alpha means pixels_
        std::uint8_t x, y, w, h;   // inside the block, x and w are multiples of 4
        std::uint8_t peak;         // its largest channel
        std::uint8_t drawn = 0;    // level on the screen now
    };
    struct Block {
        Rect rect;
        std::size_t first, last;                      // range in layers_
        std::size_t pixels, pixelsEnd, shades, shadesEnd; // and of its data
        bool dirty = true;
    };
    void add(const Image& image, int x, int y, const Rect& part, int source, const Image* cover = nullptr);
    void paint(std::span<Pixel> out, const Block& block, const Hover& hover);
    void fetch(std::span<const Pixel> out, const Block& block) const;
    bool full_ = true, alongX_ = true;
    std::vector<Layer> layers_;
    std::vector<Block> blocks_;
    std::vector<const Block*> changed_; // of this frame
    std::vector<std::uint8_t> levels_; // glow, then the constant 255 of the needles, then lamps
    Hover lastHover_;
};
}
