#pragma once
// The sign under the middle of the top branch, the same on every display: ScreenGarland.build and SignArt on Mac.
#include "core/canvas.hpp"

namespace glow {
// Look::sign for a style and language. The bulb letters and the neon exist only in English, as on Mac.
int signResource(Sign style, bool russian);
// The window of the sign, relative to ScreenSpec::bounds. Empty when there is no sign or no top branch.
Rect signRect(const Layout& plan, const ScreenSpec& screen, const Look& look);
// Adds the sign as the last panel, with edge 0, over the finished pictures of the garland. Its light is
// cut into 16 vertical slices, each one a lamp of the same engine, so the light runs through the letters.
// This panel covers a part of the top one: the windows blend one over the other, the sign is above.
void addSign(Layout& plan, Canvas& canvas, const ScreenSpec& screen, const Look& look, ArtSource& art);
}
