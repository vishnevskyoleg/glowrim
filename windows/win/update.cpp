#include "win/update.hpp"
#include <shellapi.h>

namespace glow {
// STUB (installer): opens the page of releases, the check itself comes with win/installer.
void checkUpdates(HWND from, bool) {
    ShellExecuteW(from,L"open",L"https://github.com/vishnevskyoleg/glowrim/releases",nullptr,nullptr,SW_SHOWNORMAL);
}
}
