#pragma once
// Where every branch, lamp and window goes on one display. Pure: numbers in, numbers out.
#include "core/models.hpp"

namespace glow {
struct ScreenSpec {
    Rect bounds, work;     // full display and the part without the taskbar
    double scale = 1;      // DPI / 96
    int index = 0;         // stable order, seeds the random generator like screenIndex on Mac
    bool primary = true;
    std::wstring device;   // \\.\DISPLAY1
    std::string id{};      // stays the same after unplugging, see screenId
    std::wstring name{};   // of the monitor, may be empty
    bool builtin = false;  // the panel of a laptop
    bool sign = false;     // the sign hangs on this display
    bool operator==(const ScreenSpec&) const = default;
};
struct Look {
    Model model = Model::Spruce;
    Thickness thickness = Thickness::Medium;
    unsigned edges = EdgeAll;
    bool lightBackdrop = false;
    int sign = 0;          // resource of the sign, see signResource; 0 is no sign
    bool operator==(const Look&) const = default;
};

// One piece of the garland. The list order is the drawing order.
struct Placement {
    const PieceInfo* piece = nullptr;
    int turn = 0;          // quarter turns clockwise: 0 top, 1 right, 2 bottom, 3 left
    bool mirror = false;   // only for the natural end of a branch
    RectF box;             // after the turn, pixels, relative to ScreenSpec::bounds
    bool shadow = true;
    bool corner = false;
};
struct Lamp {
    int placement = 0, sprite = 0;
    double x = 0, y = 0;   // center, pixels, relative to ScreenSpec::bounds
    double s = 0;          // position along the perimeter, clockwise from the top left, in 1/96 inch units
    int family = 0;
    double j = 0;          // random 0...1
    double g = 1;          // constant brightness spread, 0.88...1
    int channel = 0;       // 0...3 along the wire
};
// Part of the light that falls on the screen, follows the nearest lamps.
struct Bucket { Rect rect; std::vector<int> lamps; }; // rect is relative to ScreenSpec::bounds
struct Panel { Rect rect; unsigned edge = 0; };       // one window, relative to ScreenSpec::bounds
struct Layout {
    double depth = 0;      // F in Garland.swift, pixels
    double perimeter = 1;  // same units as Lamp::s
    std::vector<Placement> placements;
    std::vector<Lamp> lamps;
    std::vector<Bucket> buckets;
    std::vector<Panel> panels; // do not overlap: a pixel of the screen belongs to one window
};
Layout layout(const ScreenSpec& screen, const Look& look);
}
