#pragma once
// Pictures of one display, prepared once and reused for every frame.
#include "core/layout.hpp"

namespace glow {
struct LampDraw {
    int lamp = 0;                      // index in Layout::lamps and in the brightness array
    int ember = -1, core = -1;         // index in Canvas::sprites, already scaled and turned
    int emberX = 0, emberY = 0, coreX = 0, coreY = 0; // relative to the panel, may be partly outside
};
struct BucketDraw { int bucket = 0; Rect rect; };     // relative to the panel, inside it
struct PanelCanvas {
    Rect rect;                         // window, relative to ScreenSpec::bounds
    unsigned edge = 0;
    Image still;                       // shadows and needles, premultiplied
    Image glow;                        // light on the screen, premultiplied, lies under still
    std::vector<LampDraw> lamps;       // drawing order: all embers, then all cores
    std::vector<BucketDraw> buckets;   // do not overlap
};
struct Canvas {
    std::vector<Image> sprites;        // shared by all panels
    std::vector<PanelCanvas> panels;
};
// Loads only the pictures of the layout's model and frees them before it returns.
Canvas bake(const Layout& layout, const Look& look, double scale, ArtSource& art);
}
