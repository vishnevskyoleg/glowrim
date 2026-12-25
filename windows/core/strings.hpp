#pragma once
// Every text a person sees, in Russian and English. UTF-8.
#include "core/settings.hpp"

namespace glow {
enum class Text { Steady, Twinkle, Candle, Breathe, Wave, Sparks, Chase, Festive,
                  Hide, Show, Exit, SettingsMenu, DrawError, Count };
// system is the Windows UI language, used when Settings::language is Auto.
bool russian(Language language, bool systemRussian);
const char* text(Text id, bool russian);
}
