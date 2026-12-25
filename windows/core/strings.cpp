#include "core/strings.hpp"

namespace glow {
bool russian(Language l, bool system) { return l == Language::Auto ? system : l == Language::Russian; }

const char* text(Text id, bool ru) {
    static constexpr const char* table[][2] = {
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
        {"Brightness", "Яркость"}, // Brightness
        {"Speed", "Скорость"}, // Speed
        {"Edges", "Края"}, // Edges
        {"Displays", "Экраны"}, // Displays
        {"Backdrop", "Фон"}, // Backdrop
        {"Slim", "Тонкая"}, // SizeSlim
        {"Medium", "Средняя"}, // SizeMedium
        {"Lush", "Пышная"}, // SizeLush
        {"Slow", "Медленно"}, // SpeedSlow
        {"Normal", "Обычно"}, // SpeedNormal
        {"Fast", "Быстро"}, // SpeedFast
        {"All sides", "Весь экран"}, // EdgesAll
        {"Top and sides", "Верх и бока"}, // EdgesTop
        {"Sides and bottom", "Бока и низ"}, // EdgesBottom
        {"All displays", "Все экраны"}, // DisplaysAll
        {"Main display", "Главный экран"}, // DisplaysMain
        {"Auto", "Авто"}, // BackdropAuto
        {"Dark", "Темный"}, // BackdropDark
        {"Light", "Светлый"}, // BackdropLight
        {"Staying out of the way", "Чтобы не мешала"}, // WhenToHide
        {"Hide in full-screen apps", "Прятать в полноэкранных приложениях"}, // HideInFullScreen
        {"Dim near the pointer", "Приглушать рядом с курсором"}, // DimAtCursor
        {"Launch", "Запуск"}, // Launch
        {"Launch when I sign in to Windows", "Запускать при входе в Windows"}, // LaunchAtLogin
        {"Windows did not let Glowrim change this. Check Startup apps in Windows Settings.",
         "Windows не дала изменить автозапуск. Проверьте раздел «Автозагрузка» в Параметрах."},
        {"Shortcut", "Клавиши"}, // Hotkey
        {"Hide and show the lights", "Спрятать и показать гирлянду"}, // HotkeyWhat
        {"None", "Не использовать"}, // HotkeyNone
        {"Another app uses this shortcut. Choose a different one.",
         "Эти клавиши заняты другой программой. Выберите другое сочетание."},
        {"Language", "Язык"}, // Language
        {"Same as Windows", "Как в Windows"}, // LanguageAuto
        {"Christmas lights around your screen", "Новогодняя гирлянда вокруг экрана"}, // About
        {"Glowrim goes online only when you click Check for updates. It collects nothing about you.",
         "Программа выходит в сеть, только когда вы нажимаете «Проверить обновления». Данных о вас не собирает."},
        {"License", "Лицензия"}, // License
        {"Free for noncommercial use. Code: PolyForm Noncommercial 1.0.0. The artwork has its own terms.",
         "Бесплатно для некоммерческого использования. Код: PolyForm Noncommercial 1.0.0. У графики отдельные условия."},
        {"License text", "Текст лицензии"}, // LicenseOpen
        {"Source code", "Исходный код"}, // Source
        {"Author: Oleg Vishnevsky", "Автор: Олег Вишневский"}, // Author
        {"Default settings", "Настройки по умолчанию"}, // Reset
        {"Garland, pattern, size and behavior go back to their defaults.",
         "Вид, мигание, размер и поведение вернутся к исходным."},
        {"Reset…", "Сбросить…"}, // ResetButton
        {"Reset all Glowrim settings?", "Сбросить все настройки Glowrim?"}, // ResetAsk
        {"Garland, pattern, size and behavior go back to their defaults. Launch at sign-in stays as it is. This can't be undone.",
         "Вид, мигание, размер и поведение вернутся к исходным. Автозапуск останется как есть. Отменить сброс нельзя."},
        {"Cancel", "Отмена"}, // Cancel
        {"Windows did not open the browser. The page address:", "Windows не открыла браузер. Адрес страницы:"}, // LinkFailed
        {"Your lights are on", "Гирлянда уже горит"}, // WelcomeHead
        {"Pick your lights. Pattern and size are in Settings.",
         "Выберите вид. Мигание и размер можно поменять в настройках."},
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
        {"Chosen displays", "Выбранные экраны"}, // DisplaysChosen
        {"Hide while Zoom or Teams is in front", "Прятать, когда впереди Zoom или Teams"}, // HideOnCalls
        {"Calls in a browser are not detected.", "Звонок в браузере не распознается."}, // CallsNote
        {"Calmer while I type", "Тише, пока печатаю"}, // CalmWhileTyping
        {"Open settings", "Открыть настройки"}, // HotkeySettings
        {"Hidden: call in progress", "Спрятана: идет созвон"}, // HiddenCall
        {"Check for updates", "Проверить обновления"}, // CheckUpdates
        {"Battery below 20%", "Батарея ниже 20%"}, // LowBattery
        {"Switch to a calm pattern for 3 hours?", "Включить спокойный режим на 3 часа?"}, // LowBatteryAsk
        {"Switch", "Включить"}, // CalmYes
        {"Not now", "Не сейчас"}, // CalmNo
        {"The sign hangs on the top edge. Choose edges that include it.",
         "Надпись висит на верхнем крае. Выберите края вместе с ним."}, // SignNote
        {"Author's site", "Сайт автора"}, // AuthorSite
    };
    static_assert(std::size(table) == std::size_t(Text::Count));
    return table[std::size_t(id)][ru];
}

namespace {
// The same names as in Settings.swift and assets.json.
constexpr const char* modes[][4] = {
        {"Steady", "Ровный свет", "calm and even", "горит ровно"},
        {"Breathe", "Дыхание", "slow breath", "медленный вдох"},
        {"Chase", "Бегущий огонь", "lights run around", "огни бегут по кругу"},
        {"Twinkle", "Мерцание", "groups flicker", "группы вспыхивают"},
        {"Wave", "Волна", "rolling wave", "волна по кругу"},
        {"Sparks", "Искры", "rare sparkles", "редкие вспышки"},
        {"Candle", "Свеча", "living flame", "живое пламя"},
        {"","","",""}, // was Shuffle
        {"Festive", "Новогодняя", "6 programs", "6 программ"},
};
}
const char* title(Mode m, bool ru) { return modes[std::size_t(m)][ru]; }
const char* caption(Mode m, bool ru) { return modes[std::size_t(m)][2+ru]; }
const char* title(Model m, bool ru) {
    static constexpr const char* table[][2] = {
        {"Fir", "Пихта"},
        {"Cedar & Eucalyptus", "Кедр и эвкалипт"},
        {"Spruce & Copper Dew", "Ель в медной росе"},
        {"Snowy Spruce & Silver", "Заснеженная ель с серебром"},
        {"White Snow", "Белая снежная"},
        {"Spruce & Cluster", "Ель и кластер"},
    };
    return table[std::size_t(m)][ru];
}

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
