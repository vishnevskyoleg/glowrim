#pragma once
// Over a maximized window the top branch goes up and leaves its lower tips, so tabs and buttons are
// free. On Mac whole windows move. Here another display may be above, so the picture moves instead:
// it is cut at the edge, and the upper part of the sides is squeezed a little. No gap opens between
// the top and the sides, and nothing shows on the display above.
#include "core/canvas.hpp"
#include "core/visibility.hpp"

namespace glow {
// Displays where the first ordinary window lies along the top edge and takes most of the width.
std::vector<bool> topTaken(std::span<const Rect> screens, std::span<const Rect> work, std::span<const WindowInfo> windows);

class Slide {
public:
    // depth is Layout::depth. top is the upper side of the garland, relative to ScreenSpec::bounds.
    Slide(double depth, const Rect& work, double scale);
    double travel() const { return travel_; } // the whole way up, pixels
    int bottom() const { return top_+reach_; } // rows from here on never move
    // Which row of the picture is seen at row y, both relative to ScreenSpec::bounds. up is 0...travel.
    double source(double y, double up) const;
    // Fills the rows of `out`, the window of panel `index`, from the pictures of all panels at rest.
    // Panels with edge 0 (the sign) stay. pictures are indexed like panels, empty ones are skipped.
    void draw(std::span<Pixel> out, std::span<const PanelCanvas> panels, std::size_t index,
              std::span<const Image> pictures, double up);
    // Whether the window of this panel changes at all.
    bool moves(const PanelCanvas& p) const { return p.edge && p.edge != EdgeBottom && p.rect.y < bottom(); }
private:
    double travel_ = 0;
    int top_ = 0, reach_ = 0;
    std::vector<std::uint16_t> row_;
};
}
