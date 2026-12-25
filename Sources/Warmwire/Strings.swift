import Foundation

// MARK: - Локализация (русский / английский по языку системы; -testLang en для проверки)

enum Loc {
    static let english: Bool = {
        if let t = UserDefaults.standard.string(forKey: "testLang") { return t == "en" }
        return !(Locale.preferredLanguages.first ?? "ru").hasPrefix("ru")
    }()
    static let en: [String: String] = [
        "Ровный свет": "Steady", "Дыхание": "Breathe", "Бегущий огонь": "Chase", "Мерцание": "Twinkle",
        "Волна": "Wave", "Искры": "Sparks", "Свеча": "Candle", "Случайно": "Shuffle",
        "горит ровно": "calm and even", "медленный вдох": "slow breath", "огни бегут по кругу": "lights run around",
        "группы вспыхивают": "groups flicker", "волна по кругу": "rolling wave", "редкие вспышки": "rare sparkles",
        "живое пламя": "living flame", "меняется сам": "changes itself", "Новогодняя": "Festive", "6 программ": "6 programs",
        "Тонкая": "Slim", "Средняя": "Medium", "Пышная": "Lush",
        "Медленно": "Slow", "Обычно": "Normal", "Быстро": "Fast",
        "Весь экран": "All sides", "Верх и бока": "Top & sides", "Бока и низ": "Sides & bottom",
        "Ель в медной росе": "Spruce & Copper Dew", "Пихта и мех света": "Fir & Light Fur",
        "Пихта": "Fir", "Кедр и эвкалипт": "Cedar & Eucalyptus", "Заснеженная ель с серебром": "Snowy Spruce & Silver",
        "Белая снежная": "White Snow", "Ель и кластер": "Spruce & Cluster", "Мех света": "Light Fur",
        "Настройки Glowrim": "Glowrim Settings", "Теплый свет по краю экрана": "Warm light around your screen",
        "Гирлянда включена": "Lights on", "Гирлянда": "Lights", "Вид": "Lights", "Мигание": "Pattern", "Скорость": "Speed",
        "Яркость": "Brightness", "Размер": "Size", "Края": "Edges", "Поведение": "Behavior",
        "Прятать в полноэкранных приложениях": "Hide in full-screen apps",
        "Прятать на созвонах (Zoom, Teams, FaceTime)": "Hide during calls (Zoom, Teams, FaceTime)", "Прятать, когда впереди Zoom, Teams или FaceTime": "Hide while Zoom, Teams or FaceTime is in front",
        "Запускать при входе в систему": "Launch at login", "Значок в строке меню": "Menu bar icon",
        "Значок в Dock": "Dock icon", "Выйти из Glowrim": "Quit Glowrim",
        "Спрятать и показать": "Hide and show", "Настройки": "Settings", "Настройки…": "Settings…",
        "Спрятать гирлянду": "Hide lights", "Показать гирлянду": "Show lights",
        "Спрятать на 1 час": "Hide for 1 hour", "Спрятать до завтра": "Hide until tomorrow", "Выйти": "Quit",
        "Гирлянда не мешает кликам. Спрятать — ⌃⌥⌘G": "Lights never block clicks. Hide — ⌃⌥⌘G",
        "Батарея ниже 20%. Включить спокойный режим?": "Battery below 20%. Switch to a calm pattern?",
        "Включить": "Switch", "Не сейчас": "Not now", "Фон": "Backdrop", "Авто": "Auto", "Темный": "Dark", "Светлый": "Light",
        "Окно": "Window", "Свернуть": "Minimize", "Закрыть": "Close", "О Glowrim": "About Glowrim", "Скрыть Glowrim": "Hide Glowrim",
        "Новогодняя гирлянда вокруг экрана": "Christmas lights around your screen",
        "Спокойный режим на 1 час": "Calm mode for 1 hour", "Потише на час": "Calmer for an hour",
        "Надпись": "Sign", "Гирлянда уже горит": "Your lights are on",
        "Выберите вид и мигание. Все можно поменять потом в настройках.": "Pick a garland and a pattern. You can change everything later in Settings.",
        "Спрятать и показать гирлянду — ⌃⌥⌘G. Настройки — ⌃⌥⌘, или значок в Dock.": "Hide and show the lights — ⌃⌥⌘G. Settings — ⌃⌥⌘, or the Dock icon.",
        "Готово": "Done", "Добро пожаловать в Glowrim": "Welcome to Glowrim", "Проверить обновления…": "Check for Updates…", "Поддержать автора": "Support the Author", "Сайт": "Website",
        "Установлена последняя версия": "You have the latest version", "Доступна версия": "Version available",
        "Скачать": "Download", "Не удалось проверить обновления": "Couldn't check for updates", "Проверьте подключение к интернету.": "Check your internet connection.", "Огни по контуру выреза камеры": "Lights around the camera notch", "Нет": "None", "Буквы-лампочки": "Marquee", "Неон": "Neon", "Проволока": "Wire", "Буквы-лампочки (EN)": "Marquee", "Неон (EN)": "Neon",
        "Сбросить настройки": "Reset to defaults", "Версия": "Version",
        "Значка в строке меню не видно — без значка в Dock настройки откроются только клавишами ⌃⌥⌘,":
            "The menu bar icon is hidden — without the Dock icon, Settings open only with ⌃⌥⌘,",
        "Предпросмотр": "Preview",
        "Запуск при входе пока не включен": "Launch at login is not on yet",
        "Перетащите Glowrim в «Программы», откройте оттуда и включите запуск при входе в настройках. Из образа диска или «Загрузок» он не сработает.":
            "Drag Glowrim to Applications, open it from there and turn on Launch at login in Settings. It will not work from the disk image or Downloads.",
        "Meet в браузере не распознается": "Meet in a browser isn't detected",
        "Звонок в браузере не распознается: спрятать гирлянду можно клавишами ⌃⌥⌘G": "Browser calls aren't detected: hide the lights with ⌃⌥⌘G",
        "Спокойно до": "Calm until", "Тише, пока печатаю": "Calmer while I type",
        "Спрятана до": "Hidden until", "Спрятана: идет созвон": "Hidden: call in progress",
        "Спрятана: полноэкранное приложение": "Hidden: full-screen app",
        "Клавиши ⌃⌥⌘G заняты другой программой": "⌃⌥⌘G is taken by another app",
        "(виден, пока открыто окно)": "(shown while this window is open)",
        // вкладки окна, меню со строкой состояния, приветствие, подсказка на значок
        "О программе": "About", "О программе Glowrim": "About Glowrim", "Надпись и вырез": "Sign & notch",
        "Когда прятать": "When to hide", "Запуск и значки": "Launch & icons", "Клавиши": "Shortcuts",
        "Гирлянда горит": "Lights are on", "Гирлянда выключена": "Lights are off", "до": "until",
        "Спрятать до утра": "Hide until morning", "Обновления": "Updates", "Исходный код": "Source code",
        "Автор": "Author", "Олег Вишневский": "Oleg Vishnevsky", "Понравилась гирлянда?": "Enjoying the lights?",
        "Все настройки по умолчанию": "Restore all defaults", "Сбросить настройки…": "Reset Settings…",
        "Сбросить все настройки Glowrim?": "Reset all Glowrim settings?", "Сбросить": "Reset", "Отмена": "Cancel",
        "Вид, мигание, размер и поведение вернутся к исходным.": "Lights, pattern, size and behavior go back to their defaults.",
        "Бесплатно, исходный код открыт для просмотра. Без разрешений и без аналитики.": "Free, source available. No permissions, no analytics.",
        "Открыть GitHub": "Open GitHub", "Glowrim на GitHub": "Glowrim on GitHub",
        "Проверьте подключение к интернету. Последняя версия всегда есть на GitHub.": "Check your internet connection. The latest version is always on GitHub.",
        "Выберите вид. Мигание и размер — потом в настройках.": "Pick your lights. Pattern and size are in Settings.",
        "Зажигать при входе в систему": "Light up at login",
        "Glowrim живет в строке меню: значок с елочкой вверху справа.\nСпрятать и показать — ⌃⌥⌘G.": "Glowrim lives in the menu bar: the tree icon at the top right.\nHide and show with ⌃⌥⌘G.",
        "Glowrim здесь: щелкните значок, чтобы спрятать гирлянду, сменить вид или открыть настройки.": "Glowrim lives here: click the icon to hide the lights, change them or open Settings.",
        "Значок Glowrim не поместился в строку меню. Настройки: ⌃⌥⌘ и запятая. Спрятать гирлянду: ⌃⌥⌘G.": "The Glowrim icon didn't fit in the menu bar. Settings: ⌃⌥⌘ and comma. Hide the lights: ⌃⌥⌘G.",
    ]
}

func L(_ s: String) -> String {
    guard Loc.english else { return s }
    return Loc.en[s] ?? s
}
