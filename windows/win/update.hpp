#pragma once
// "Check for updates": the only network request of the program, only after a click.
#include "core/update.hpp"
#include <windows.h>

namespace glow {
// Returns at once, the garland keeps moving. The answer opens a window over `from`.
void checkUpdates(HWND from, Language language);

std::string ownVersion(); // from the properties of this EXE

struct Address { const wchar_t* host; const wchar_t* path; WORD port; bool secure; };
// Blocks for at most about a minute. Sends the version of Glowrim and nothing about the person or the PC.
Answer download(const Address& from, const std::wstring& version);
}
