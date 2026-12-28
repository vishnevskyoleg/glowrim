#include "core/strings.hpp"
#include <array>

namespace glow {
namespace {
constexpr LanguageInfo known[] = {
    {Language::Russian,"ru","Русский","Segoe UI"},
    {Language::English,"en","English","Segoe UI"},
    {Language::Kazakh,"kk","Қазақша","Segoe UI"},
    {Language::German,"de","Deutsch","Segoe UI"},
    {Language::Spanish,"es","Español","Segoe UI"},
    {Language::French,"fr","Français","Segoe UI"},
    {Language::Italian,"it","Italiano","Segoe UI"},
    {Language::Polish,"pl","Polski","Segoe UI"},
    {Language::Portuguese,"pt-BR","Português (Brasil)","Segoe UI"},
    {Language::Japanese,"ja","日本語","Yu Gothic UI"},
    {Language::ChineseSimplified,"zh-Hans","简体中文","Microsoft YaHei UI"},
    {Language::ChineseTraditional,"zh-Hant","繁體中文","Microsoft JhengHei UI"},
};

constexpr const char* table[][2] = {
    {"Lights are on", "Гирлянда горит"}, // LightsOn
    {"Lights are off", "Гирлянда выключена"}, // LightsOff
    {"Hidden until", "Спрятана до"}, // HiddenUntil
    {"Hidden: full-screen app", "Спрятана: полноэкранное приложение"}, // HiddenFullScreen
    {"Show lights", "Показать гирлянду"}, // Show
    {"Hide lights", "Спрятать гирлянду"}, // Hide
    {"Hide for 1 hour", "Спрятать на 1 час"}, // HideHour
    {"Hide until morning", "Спрятать до утра"}, // HideMorning
    {"Settings…", "Настройки…"}, // SettingsMenu
    {"Releases page", "Страница выпусков"}, // Releases
    {"About Glowrim", "О программе"}, // AboutMenu
    {"Exit", "Выход"}, // Exit
    {"Glowrim Settings", "Настройки Glowrim"}, // SettingsTitle
    {"Welcome to Glowrim", "Добро пожаловать в Glowrim"}, // WelcomeTitle
    {"Lights", "Гирлянда"}, // PageGarland
    {"Behavior", "Поведение"}, // PageBehavior
    {"About", "О программе"}, // PageAbout
    {"Garland", "Вид"}, // Look
    {"Pattern", "Мигание"}, // Pattern
    {"Size", "Размер"}, // Size
    {"Snow", "Снег"}, // Snow
    {"Light", "Слабый"}, // SnowLight
    {"Moderate", "Умеренный"}, // SnowModerate
    {"Heavy", "Сильный"}, // SnowHeavy
    {"Brightness", "Яркость"}, // Brightness
    {"Speed", "Скорость"}, // Speed
    {"Edges", "Края"}, // Edges
    {"Backdrop", "Фон"}, // Backdrop
    {"Slim", "Тонкая"}, // SizeSlim
    {"Medium", "Средняя"}, // SizeMedium
    {"Lush", "Пышная"}, // SizeLush
    {"Slow", "Медленно"}, // SpeedSlow
    {"Normal", "Обычно"}, // SpeedNormal
    {"Fast", "Быстро"}, // SpeedFast
    {"All sides", "Весь экран"}, // EdgesAll
    {"Top & sides", "Верх и бока"}, // EdgesTop
    {"Sides & bottom", "Бока и низ"}, // EdgesBottom
    {"Auto", "Авто"}, // BackdropAuto
    {"Dark", "Темный"}, // BackdropDark
    {"Light", "Светлый"}, // BackdropLight
    {"Stay out of the way", "Не мешать работе"}, // WhenToHide
    {"Hide in full-screen apps", "Прятать в полноэкранных приложениях"}, // HideInFullScreen
    {"Dim near the pointer", "Приглушать рядом с курсором"}, // DimAtCursor
    {"Launch", "Запуск"}, // Launch
    {"Launch when I sign in to Windows", "Запускать при входе в Windows"}, // LaunchAtLogin
    {"Windows did not let Glowrim change this. Check Startup apps in Windows Settings.",
     "Windows не дала изменить автозапуск. Проверьте раздел «Автозагрузка» в Параметрах."},
    {"This is a temporary folder. Unpack Glowrim to a permanent one and start it there.",
     "Это временная папка. Распакуйте Glowrim в постоянную и запустите оттуда."}, // LaunchTemporary
    {"Shortcut", "Клавиши"}, // Hotkey
    {"Hide and show the lights", "Спрятать и показать гирлянду"}, // HotkeyWhat
    {"No shortcut", "Без клавиш"}, // HotkeyNone
    {"Another app uses this shortcut. Choose a different one.",
     "Эти клавиши заняты другой программой. Выберите другое сочетание."},
    {"Language", "Язык"}, // Language
    {"Same as Windows", "Как в Windows"}, // LanguageAuto
    {"Add some Christmas spirit to your desktop", "Добавь себе новогоднего настроения"}, // About
    {"Glowrim goes online only when you click Check for updates. It collects nothing about you.",
     "Программа выходит в сеть, только когда вы нажимаете «Проверить обновления». Данных о вас не собирает."},
    {"License", "Лицензия"}, // License
    {"Free for noncommercial use. Code: PolyForm Noncommercial 1.0.0. The artwork has its own terms.",
     "Бесплатно для некоммерческого использования. Код: PolyForm Noncommercial 1.0.0. У графики отдельные условия."},
    {"License text", "Текст лицензии"}, // LicenseOpen
    {"Source code", "Исходный код"}, // Source
    {"Author: Oleg Vishnevsky", "Автор: Олег Вишневский"}, // Author
    {"Default settings", "Настройки по умолчанию"}, // Reset
    {"Lights, pattern, shortcuts, language and behavior go back to their defaults.",
     "Вид, мигание, клавиши, язык и поведение вернутся к исходным."},
    {"Reset…", "Сбросить…"}, // ResetButton
    {"Reset all Glowrim settings?", "Сбросить все настройки Glowrim?"}, // ResetAsk
    {"Lights, pattern, shortcuts, language and behavior go back to their defaults. Launch at sign-in stays as it is. This can't be undone.",
     "Вид, мигание, клавиши, язык и поведение вернутся к исходным. Запуск при входе не изменится. Отменить сброс нельзя."},
    {"Cancel", "Отмена"}, // Cancel
    {"Windows did not open the browser. The page address:", "Windows не открыла браузер. Адрес страницы:"}, // LinkFailed
    {"Your lights are on", "Гирлянда уже горит"}, // WelcomeHead
    {"Pick your garland. Pattern and size are in Settings.",
     "Выберите вид. Мигание и размер меняются в настройках."},
    {"The Glowrim icon is next to the clock. If you don't see it, click the Hidden icons arrow to the left of the clock. You can drag the icon from there to the taskbar.",
     "Значок Glowrim стоит у часов. Если его не видно, нажмите стрелку «Скрытые значки» слева от часов. Значок можно перетащить оттуда на панель задач."},
    {"Hide and show the lights:", "Спрятать и показать гирлянду:"}, // WelcomeKeys
    {"Another app uses the shortcut for the lights. You can choose a different one in Settings.",
     "Клавиши для показа гирлянды заняты другой программой. Другие можно выбрать в настройках."},
    {"Done", "Готово"}, // Done
    {"Lights are hidden", "Гирлянда спрятана"}, // HiddenLocked
    {"until", "до"}, // UntilTime
    {"Windows could not draw the garland. Glowrim has stopped.",
     "Windows не смогла нарисовать гирлянду. Glowrim остановлен."},
    {"Calmer for an hour", "Потише на час"}, // CalmHour
    {"Calmer until", "Потише до"}, // CalmUntil
    {"Sign", "Надпись"}, // Sign
    {"None", "Нет"}, // SignNone
    {"Marquee", "Буквы-лампочки (EN)"}, // SignMarquee
    {"Neon", "Неон (EN)"}, // SignNeon
    {"Wire", "Проволока"}, // SignWire
    {"Hide while Zoom or Teams is in front", "Прятать, когда впереди Zoom или Teams"}, // HideOnCalls
    {"Calls in a browser aren't detected.", "Звонки в браузере не распознаются."}, // CallsNote
    {"Calmer while I type", "Потише, пока печатаю"}, // CalmWhileTyping
    {"Open settings", "Открыть настройки"}, // HotkeySettings
    {"Hidden: a call app is in front", "Спрятана: впереди программа для звонков"}, // HiddenCall
    {"Check for updates", "Проверить обновления"}, // CheckUpdates
    {"Battery below 20%", "Батарея ниже 20%"}, // LowBattery
    {"Switch to a calm pattern for 3 hours?", "Включить спокойный режим на 3 часа?"}, // LowBatteryAsk
    {"Switch", "Включить"}, // CalmYes
    {"Not now", "Не сейчас"}, // CalmNo
    {"The sign hangs on the top edge. Choose edges that include it.",
     "Надпись висит на верхнем крае. Выберите края вместе с ним."}, // SignNote
    {"Author's site", "Сайт автора"}, // AuthorSite
    {"Switches to Breathe after 3 seconds of typing. Your pattern returns after a pause of 10 seconds.",
     "Через 3 секунды набора включается «Дыхание», после паузы в 10 секунд возвращается ваш режим."}, // CalmTypingNote
    {"Couldn't save your settings", "Не удалось сохранить настройки"}, // SaveFailed
    {"Windows did not open the Glowrim window. Close a few programs and try again.",
     "Windows не открыла окно Glowrim. Закройте несколько программ и попробуйте еще раз."}, // WindowError
    {"Glowrim is already running but does not answer. End it in Task Manager and start it again.",
     "Glowrim уже запущен, но не отвечает. Завершите его в Диспетчере задач и запустите снова."}, // NoAnswer
    {"Fir", "Пихта"}, // ModelFir, the same names as in assets.json
    {"Cedar & Eucalyptus", "Кедр и эвкалипт"},
    {"Spruce in Copper Dew", "Ель в медной росе"},
    {"Snowy Spruce with Silver", "Заснеженная ель с серебром"},
    {"White Snow", "Белая снежная"},
    {"Spruce & Cluster", "Ель и кластер"},
    {"Steady", "Ровный свет"}, // ModeSteady, the same names as in Settings.swift
    {"Breathe", "Дыхание"},
    {"Chase", "Бегущий огонь"},
    {"Twinkle", "Мерцание"},
    {"Wave", "Волна"},
    {"Sparks", "Искры"},
    {"Candle", "Свеча"},
    {"Festive", "Новогодняя"},
    {"calm and even", "горит ровно"}, // NoteSteady
    {"slow breath", "медленный вдох"},
    {"lights run around", "огни бегут по кругу"},
    {"groups flicker", "группы вспыхивают"},
    {"rolling wave", "волна по кругу"},
    {"rare sparkles", "редкие вспышки"},
    {"living flame", "живое пламя"},
    {"6 programs", "6 программ"},
    {"Version available:", "Доступна версия"}, // UpdateAvailable
    {"You have %@. The download page opens in your browser.",
     "У вас %@. Страница загрузки откроется в браузере."}, // UpdateOwn
    {"Download", "Скачать"}, // Download
    {"You have the latest version", "Установлена последняя версия"}, // UpdateLatest
    {"Couldn't check for updates", "Не удалось проверить обновления"}, // UpdateFailed
    {"Check your internet connection. The latest version is always on GitHub.",
     "Проверьте подключение к интернету. Последняя версия всегда есть на GitHub."}, // UpdateOffline
    {"GitHub limits how many checks one network can make. Try again later or open the release page.",
     "GitHub ограничивает число проверок из одной сети. Повторите позже или откройте страницу выпуска."}, // UpdateLimited
    {"GitHub limits how many checks one network can make. Try again after %@ or open the release page.",
     "GitHub ограничивает число проверок из одной сети. Повторите после %@ или откройте страницу выпуска."}, // UpdateLimitedUntil
    {"No usable answer from GitHub. Try again later or open the release page.",
     "От GitHub не пришло нужного ответа. Повторите позже или откройте страницу выпуска."}, // UpdateBroken
    {"Open GitHub", "Открыть GitHub"}, // OpenGitHub
};
static_assert(std::size(table) == std::size_t(Text::Count));

// The other languages have a file each in core/languages.
struct Line { Text id; const char* words; };
using Lines = std::array<const char*,std::size_t(Text::Count)>;
// In the order of Text. A text that is missing or written twice stops the compiler here.
template<std::size_t N> consteval Lines sorted(const Line (&lines)[N]) {
    static_assert(N == std::size_t(Text::Count));
    Lines out{};
    for (const Line& l : lines) {
        if (out[std::size_t(l.id)]) throw "written twice";
        out[std::size_t(l.id)] = l.words;
    }
    return out;
}
// more languages
constexpr Line kazakh[] = {
#include "core/languages/kk.inc"
};
constexpr Line german[] = {
#include "core/languages/de.inc"
};
constexpr Line spanish[] = {
#include "core/languages/es.inc"
};
constexpr Line french[] = {
#include "core/languages/fr.inc"
};
constexpr Line italian[] = {
#include "core/languages/it.inc"
};
constexpr Line polish[] = {
#include "core/languages/pl.inc"
};
constexpr Line portuguese[] = {
#include "core/languages/pt-BR.inc"
};
constexpr Line japanese[] = {
#include "core/languages/ja.inc"
};
constexpr Line chineseSimplified[] = {
#include "core/languages/zh-Hans.inc"
};
constexpr Line chineseTraditional[] = {
#include "core/languages/zh-Hant.inc"
};
constexpr Lines more[] = {sorted(kazakh), sorted(german), sorted(spanish), sorted(french), sorted(italian), sorted(polish), sorted(portuguese), sorted(japanese), sorted(chineseSimplified), sorted(chineseTraditional)};
// end of more languages

constexpr Text plus(Text first, int n) { return Text(int(first)+n); }
// Shuffle, number 7 on Mac, is not offered.
constexpr int row(Mode m) { return m == Mode::Festive ? 7 : int(m); }
}

std::span<const LanguageInfo> languages() { return known; }
const LanguageInfo& languageInfo(Language l) {
    for (const auto& i : known) if (i.id == l) return i;
    return known[1];
}
Language languageOf(std::string_view tag) {
    const auto base = [](std::string_view s) { return s.substr(0,s.find_first_of("-_")); };
    if (base(tag) == "zh") { // two scripts: by name, or by the place that uses the traditional one
        for (const char* part : {"Hant","TW","HK","MO"})
            if (tag.find("Hans") == tag.npos && tag.find(part) != tag.npos) return Language::ChineseTraditional;
        return Language::ChineseSimplified;
    }
    for (const auto& i : known) if (base(tag) == base(i.tag)) return i.id;
    return Language::English;
}

const char* text(Text id, Language l) {
    const std::size_t n = std::size_t(id);
    return l > Language::English ? more[std::size_t(l)-std::size_t(Language::English)-1][n] : table[n][l == Language::Russian];
}
std::string text(Text id, Language l, std::string_view value) {
    std::string s = text(id,l);
    if (const auto at = s.find("%@"); at != s.npos) return s.replace(at,2,value);
    return (s += " ") += value;
}
const char* title(Model m, Language l) { return text(plus(Text::ModelFir,int(m)),l); }
const char* title(Mode m, Language l) { return text(plus(Text::ModeSteady,row(m)),l); }
const char* caption(Mode m, Language l) { return text(plus(Text::NoteSteady,row(m)),l); }

std::string keyName(Hotkey k) {
    if (!k.key) return {};
    std::string s;
    if (k.modifiers & 2) s += "Ctrl+";
    if (k.modifiers & 1) s += "Alt+";
    if (k.modifiers & 4) s += "Shift+";
    if (k.modifiers & 8) s += "Win+";
    if ((k.key >= 'A' && k.key <= 'Z') || (k.key >= '0' && k.key <= '9')) return s+char(k.key);
    if (k.key >= 0x70 && k.key <= 0x87) return s+"F"+std::to_string(k.key-0x6F);
    if (k.key == 0xBC) return s+",";
    return s+"#"+std::to_string(k.key);
}
}
