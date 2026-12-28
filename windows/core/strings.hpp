#pragma once
// Every text a person sees, in Russian and English. UTF-8.
#include "core/settings.hpp"

namespace glow {
enum class Text {
    LightsOn, LightsOff, HiddenUntil, HiddenFullScreen, Show, Hide, HideHour, HideMorning, SettingsMenu,
    Releases, AboutMenu, Exit, SettingsTitle, WelcomeTitle, PageGarland, PageBehavior, PageAbout, Look,
    Pattern, Size, Snow, SnowLight, SnowModerate, SnowHeavy, Brightness, Speed, Edges, Backdrop, SizeSlim, SizeMedium, SizeLush,
    SpeedSlow, SpeedNormal, SpeedFast, EdgesAll, EdgesTop, EdgesBottom,
    BackdropAuto, BackdropDark, BackdropLight, WhenToHide, HideInFullScreen, DimAtCursor, Launch,
    LaunchAtLogin, LaunchFailed, LaunchTemporary, Hotkey, HotkeyWhat, HotkeyNone, HotkeyTaken, Language, LanguageAuto,
    About, Network, License, LicenseLine, LicenseOpen, Source, Author, Reset, ResetLine, ResetButton,
    ResetAsk, ResetDetails, Cancel, LinkFailed, WelcomeHead, WelcomeLine, WelcomeWhere, WelcomeKeys,
    WelcomeNoKeys, Done, HiddenLocked, UntilTime, DrawError,
    CalmHour, CalmUntil, Sign, SignNone, SignMarquee, SignNeon, SignWire,
    HideOnCalls, CallsNote, CalmWhileTyping, HotkeySettings, HiddenCall, CheckUpdates, LowBattery, LowBatteryAsk, CalmYes, CalmNo, SignNote, AuthorSite, CalmTypingNote,
    SaveFailed, WindowError, NoAnswer,
    Count
};
// system is the Windows UI language, used when Settings::language is Auto.
bool russian(Language language, bool systemRussian);
const char* text(Text id, bool russian);
const char* title(Model m, bool russian);
const char* title(Mode m, bool russian);
const char* caption(Mode m, bool russian);
std::string keyName(Hotkey key);  // "Ctrl+Alt+G", empty when the shortcut is off
// Offered in the settings window. Windows itself uses none of them.
inline constexpr Hotkey offeredKeys[] = {{3,'G'}, {7,'G'}, {3,'L'}, {3,0x79}};       // hide and show
inline constexpr Hotkey offeredSettingsKeys[] = {{3,0xBC}, {7,0xBC}, {3,'P'}, {3,0x78}}; // open the settings
}
