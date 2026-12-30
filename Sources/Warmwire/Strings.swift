import Foundation

// MARK: - Локализация: язык системы или выбранный для Glowrim в «Системных настройках», -testLang <язык> для проверки
//
// Ключ — русская строка. У каждого языка свой словарь: здесь английский, остальные в Strings.<язык>.swift.
// Нет перевода или нет языка — английский.

/// Языки программы. Те же коды стоят в CFBundleLocalizations (build.sh).
enum Language: String, CaseIterable {
    case russian = "ru", english = "en", kazakh = "kk", german = "de", spanish = "es", french = "fr", italian = "it",
         polish = "pl", portuguese = "pt-BR", japanese = "ja", chineseSimplified = "zh-Hans", chineseTraditional = "zh-Hant"

    /// Язык по коду системы: «ru-RU», «zh-Hant-TW». nil — такого языка нет.
    init?(tag: String) {
        let base = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() } ?? ""
        switch base {
        case "zh":      // два письма: по названию или по месту, где принято традиционное
            let parts = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
            self = !parts.contains("Hans") && parts.contains(where: ["Hant", "TW", "HK", "MO"].contains) ? .chineseTraditional : .chineseSimplified
        case "pt": self = .portuguese
        default:
            guard let l = Language(rawValue: base) else { return nil }
            self = l
        }
    }

    /// Переводы по русским строкам. У русского их нет: ключ и есть строка.
    var words: [String: String] {
        switch self {
        case .russian: return [:]
        case .english: return Loc.en
        case .kazakh: return Loc.kk
        case .german: return Loc.de
        case .spanish: return Loc.es
        case .french: return Loc.fr
        case .italian: return Loc.it
        case .polish: return Loc.pl
        case .portuguese: return Loc.ptBR
        case .japanese: return Loc.ja
        case .chineseSimplified: return Loc.zhHans
        case .chineseTraditional: return Loc.zhHant
        }
    }
}

enum Loc {
    static let language: Language = {
        if let t = UserDefaults.standard.string(forKey: "testLang") { return Language(tag: t) ?? .english }
        return Language(tag: Locale.preferredLanguages.first ?? "ru") ?? .english
    }()
    private static let words = language.words

    /// Строка на языке программы.
    static func word(_ s: String) -> String { word(s, language, words) }
    static func word(_ s: String, _ l: Language) -> String { word(s, l, l.words) }
    private static func word(_ s: String, _ l: Language, _ words: [String: String]) -> String {
        l == .russian ? s : words[s] ?? en[s] ?? s
    }

    static func join(_ text: String, _ value: String) -> String {
        text.contains("%@") ? text.replacingOccurrences(of: "%@", with: value) : text + " " + value
    }

    static let en: [String: String] = [
        "Ровный свет": "Steady",
        "Дыхание": "Breathe",
        "Бегущий огонь": "Chase",
        "Мерцание": "Twinkle",
        "Волна": "Wave",
        "Искры": "Sparks",
        "Свеча": "Candle",
        "Случайно": "Shuffle",
        "горит ровно": "calm and even",
        "медленный вдох": "slow breath",
        "огни бегут по кругу": "lights run around",
        "группы вспыхивают": "groups flicker",
        "волна по кругу": "rolling wave",
        "редкие вспышки": "rare sparkles",
        "живое пламя": "living flame",
        "меняется сам": "changes itself",
        "Новогодняя": "Festive",
        "6 программ": "6 programs",
        "Тонкая": "Slim",
        "Средняя": "Medium",
        "Пышная": "Lush",
        "Медленно": "Slow",
        "Обычно": "Normal",
        "Быстро": "Fast",
        "Весь экран": "All sides",
        "Верх и бока": "Top & sides",
        "Бока и низ": "Sides & bottom",
        "Ель в медной росе": "Spruce in Copper Dew",
        "Пихта": "Fir",
        "Кедр и эвкалипт": "Cedar & Eucalyptus",
        "Заснеженная ель с серебром": "Snowy Spruce with Silver",
        "Белая снежная": "White Snow",
        "Ель и кластер": "Spruce & Cluster",
        "Настройки Glowrim": "Glowrim Settings",
        "Гирлянда": "Lights",
        "Вид": "Garland",
        "Мигание": "Pattern",
        "Скорость": "Speed",
        "Яркость": "Brightness",
        "Размер": "Size",
        "Края": "Edges",
        "Поведение": "Behavior",
        "Прятать в полноэкранных приложениях": "Hide in full-screen apps",
        "Прятать, когда впереди Zoom, Teams или FaceTime": "Hide while Zoom, Teams or FaceTime is in front",
        "Запускать при входе в систему": "Launch at login",
        "Значок в строке меню": "Menu bar icon",
        "Значок в Dock": "Dock icon",
        "Выйти из Glowrim": "Quit Glowrim",
        "Спрятать и показать": "Hide and show",
        "Настройки…": "Settings…",
        "Спрятать гирлянду": "Hide lights",
        "Показать гирлянду": "Show lights",
        "Спрятать на 1 час": "Hide for 1 hour",
        "Батарея ниже 20%. Включить спокойный режим?": "Battery below 20%. Switch to a calm pattern?",
        "Включить": "Switch",
        "Не сейчас": "Not now",
        "Авто": "Auto",
        "Темный": "Dark",
        "Светлый": "Light",
        "Окно": "Window",
        "Свернуть": "Minimize",
        "Закрыть": "Close",
        "Добавь себе новогоднего настроения": "Add some Christmas spirit to your desktop",
        "Потише на час": "Calmer for an hour",
        "Надпись": "Sign",
        "Гирлянда уже горит": "Your lights are on",
        "Готово": "Done",
        "Добро пожаловать в Glowrim": "Welcome to Glowrim",
        "Проверить обновления…": "Check for Updates…",
        "Поддержать автора": "Support the Author",
        "Сайт": "Website",
        "Установлена последняя версия": "You have the latest version",
        "Доступна версия": "New version available:",
        "Скачать": "Download",
        "Не удалось проверить обновления": "Couldn't check for updates",
        "Огни по контуру выреза камеры": "Lights around the camera notch",
        "Нет": "None",
        "Проволока": "Wire",
        "Буквы-лампочки (EN)": "Marquee",
        "Неон (EN)": "Neon",
        "Версия": "Version",
        "Запуск при входе пока не включен": "Launch at login is not on yet",
        "Перетащите Glowrim в «Программы», откройте оттуда и включите запуск при входе в настройках. Из образа диска или «Загрузок» он не сработает.": "Drag Glowrim to Applications, open it from there and turn on Launch at login in Settings. It will not work from the disk image or Downloads.",
        "Спрятана до": "Hidden until",
        "Спрятана: полноэкранное приложение": "Hidden: full-screen app",
        "О программе": "About",
        "О программе Glowrim": "About Glowrim",
        "Запуск и значки": "Launch & icons",
        "Клавиши": "Shortcuts",
        "Гирлянда горит": "Lights are on",
        "Гирлянда выключена": "Lights are off",
        "до": "until",
        "Спрятать до утра": "Hide until morning",
        "Обновления": "Updates",
        "Исходный код": "Source code",
        "Автор": "Author",
        "Олег Вишневский": "Oleg Vishnevsky",
        "Понравилась гирлянда?": "Enjoying the lights?",
        "Все настройки по умолчанию": "Restore all defaults",
        "Сбросить настройки…": "Reset Settings…",
        "Сбросить все настройки Glowrim?": "Reset all Glowrim settings?",
        "Сбросить": "Reset",
        "Отмена": "Cancel",
        "Бесплатно, исходный код открыт для просмотра. Без разрешений и без аналитики.": "Free, source available. No permissions, no analytics.",
        "Открыть GitHub": "Open GitHub",
        "Glowrim на GitHub": "Glowrim on GitHub",
        "Проверьте подключение к интернету. Последняя версия всегда есть на GitHub.": "Check your internet connection. The latest version is always on GitHub.",
        "Зажигать при входе в систему": "Light up at login",
        "Glowrim здесь: щелкните значок, чтобы спрятать гирлянду, сменить вид или открыть настройки.": "Glowrim lives here: click the icon to hide the lights, change them or open Settings.",
        "Надпись видна, когда гирлянда есть сверху": "The sign shows when the lights include the top edge",
        "Клавиши %@ заняты": "%@ is taken",
        "Не мешать работе": "Stay out of the way",
        "Звонки в браузере не распознаются": "Calls in a browser aren't detected",
        "Потише, пока печатаю": "Calmer while I type",
        "Через 3 секунды набора включается «Дыхание», после паузы в 10 секунд возвращается ваш режим": "Switches to Breathe after 3 seconds of typing. Your pattern returns after 10 seconds without a key press",
        "Открыть настройки": "Open Settings",
        "Не срабатывают? Сочетание могла занять другая программа, выберите другое.": "Not working? Another app may be using the shortcut. Pick a different one.",
        "Виден всегда, пока нет значка в строке меню": "Always shown while the menu bar icon is off",
        "Сейчас виден, только пока открыто это окно": "Shown only while this window is open",
        "Виден и так: значок в строке меню не поместился": "Shown anyway: the menu bar icon didn't fit",
        "Это сочетание занято в macOS, выберите другое": "macOS already uses this shortcut. Pick a different one",
        "Выбрано": "Selected", "Раздел настроек": "Settings section",
        "Без клавиш": "No shortcut",
        "запятая": "comma",
        "Вид, мигание, клавиши и поведение вернутся к исходным. Запуск при входе не изменится.": "Lights, pattern, shortcuts and behavior go back to their defaults. Launch at login stays as it is.",
        "Выберите вид. Мигание и размер меняются в настройках.": "Pick your garland. Pattern and size are in Settings.",
        "Glowrim живет в строке меню: значок с елочкой вверху справа.": "Glowrim lives in the menu bar: the tree icon at the top right.",
        "Спрятать и показать: %@.": "Hide and show: %@.",
        "Значок Glowrim не поместился в строку меню, поэтому он стоит в Dock. Оттуда же открываются настройки.": "The Glowrim icon didn't fit in the menu bar, so it is in the Dock. Click it to open Settings.",
        "Спрятана: впереди программа для звонков": "Hidden: a call app is in front",
        "Не получилось: %@": "Failed: %@",
        "Разрешите Glowrim в «Системных настройках»: «Основные» › «Объекты входа».": "Allow Glowrim in System Settings › General › Login Items.",
        "GitHub ограничивает число проверок из одной сети. Повторите после %@ или откройте страницу выпуска.": "GitHub limits how many checks one network can make. Try again after %@ or open the release page.",
        "GitHub ограничивает число проверок из одной сети. Повторите позже или откройте страницу выпуска.": "GitHub limits how many checks one network can make. Try again later or open the release page.",
        "От GitHub не пришло нужного ответа. Повторите позже или откройте страницу выпуска.": "No usable answer from GitHub. Try again later or open the release page.",
    ]
}

func L(_ s: String) -> String { Loc.word(s) }

/// То же со вставкой: клавиши, имя экрана. Место вставки в строке — %@.
func LF(_ s: String, _ arg: String) -> String { L(s).replacingOccurrences(of: "%@", with: arg) }

/// То же со значением: время, версия. Обычно оно идет после строки, но в казахском или японском «до 16:30» —
/// это «16:30 уақытына дейін» и «16:30まで»: там место значения в переводе отмечено %@.
func LV(_ s: String, _ value: String) -> String { Loc.join(L(s), value) }
