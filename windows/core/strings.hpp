#pragma once
// Every text a person sees, in every language of the program. UTF-8.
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
    ModelFir, ModelCedar, ModelSpruce, ModelSnowSilver, ModelWhiteSnow, ModelSpruceCluster, // in the order of Model
    ModeSteady, ModeBreathe, ModeChase, ModeTwinkle, ModeWave, ModeSparks, ModeCandle, ModeFestive,
    NoteSteady, NoteBreathe, NoteChase, NoteTwinkle, NoteWave, NoteSparks, NoteCandle, NoteFestive,
    UpdateAvailable, UpdateOwn, Download, UpdateLatest, UpdateFailed, UpdateOffline, UpdateLimited, UpdateLimitedUntil, UpdateBroken, OpenGitHub,
    Count
};
struct LanguageInfo {
    Language id;
    const char* tag;  // "ru", "zh-Hans"
    const char* name; // the way its speakers write it
    const char* font; // of the settings window
};
// In the order of the enum, without Auto: the lines of the combo box after "Same as Windows".
std::span<const LanguageInfo> languages();
const LanguageInfo& languageInfo(Language language);
// The language for a tag from Windows: "ru-RU", "zh-TW". English if Glowrim does not have it.
Language languageOf(std::string_view tag);
// What Settings::language means now, never Auto. system is the language of Windows itself.
inline Language resolved(Language language, Language system) { return language == Language::Auto ? system : language; }

const char* text(Text id, Language language);
// The same with a value: a time, a version. It goes to the place of %@, and after the text if there is none.
std::string text(Text id, Language language, std::string_view value);
const char* title(Model m, Language language);
const char* title(Mode m, Language language);
const char* caption(Mode m, Language language);
std::string keyName(Hotkey key);  // "Ctrl+Alt+G", empty when the shortcut is off
// Offered in the settings window. Windows itself uses none of them.
inline constexpr Hotkey offeredKeys[] = {{3,'G'}, {7,'G'}, {3,'L'}, {3,0x79}};       // hide and show
inline constexpr Hotkey offeredSettingsKeys[] = {{3,0xBC}, {7,0xBC}, {3,'P'}, {3,0x78}}; // open the settings
}
