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
        {"Snow", "Снег"},
        {"Light", "Слабый"},
        {"Moderate", "Умеренный"},
        {"Heavy", "Сильный"},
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
        {"Spruce in Copper Dew", "Ель в медной росе"},
        {"Snowy Spruce with Silver", "Заснеженная ель с серебром"},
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
