#pragma once
// "Check for updates": the only network request of the program, only after a click.
#include <windows.h>

namespace glow {
// Returns at once, the garland keeps moving. The answer opens a window over `from`.
void checkUpdates(HWND from, bool russian);
}
