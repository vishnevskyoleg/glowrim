import AppKit
import Combine

/// Название приложения — в одной константе.
enum AppName {
    static let value = "Glowrim"
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
}

/// Что открыто: сейчас все модели, режимы и «Края».
enum Store {
    static let paidEnabled = false                     // ограничений нет, все открыто
    static let freeModels: Set<String> = ["spruce", "fir", "cedar", "snowsilver", "whitesnow", "sprucecluster"]
    static let freeModes: Set<BlinkMode> = [.steady, .twinkle]
}

/// Надпись под вырезом камеры.
enum SignStyle: Int, CaseIterable, Identifiable {
    case none = 0, marquee, neon, wire
    var id: Int { rawValue }
    /// «Буквы-лампочки» и «Неон» рисуют английскую надпись — в русском интерфейсе это подписано.
    var title: String { L(["Нет", "Буквы-лампочки (EN)", "Неон (EN)", "Проволока"][rawValue]) }
    /// Имя набора картинок: русская надпись есть только у «Проволоки».
    var assetName: String? {
        switch self {
        case .none: return nil
        case .marquee: return "marquee-en"
        case .neon: return "neon-en"
        case .wire: return Loc.english ? "wire-en" : "wire-ru"
        }
    }
}

enum BlinkMode: Int, CaseIterable, Identifiable {
    case steady = 0, breathe, chase, twinkle, wave, sparks, candle, shuffle, festive
    var id: Int { rawValue }
    var title: String {
        L(["Ровный свет", "Дыхание", "Бегущий огонь", "Мерцание", "Волна", "Искры", "Свеча", "Случайно", "Новогодняя"][rawValue])
    }
    var caption: String {
        L(["горит ровно", "медленный вдох", "огни бегут по кругу", "группы вспыхивают", "волна по кругу",
           "редкие вспышки", "живое пламя", "меняется сам", "6 программ"][rawValue])
    }
    /// Порядок в окне и меню: от спокойного к яркому; по умолчанию «Мерцание», «Новогодняя» последней.
    static var ordered: [BlinkMode] { [.twinkle, .steady, .candle, .breathe, .wave, .sparks, .chase, .festive] }
    static let defaultMode: BlinkMode = .twinkle
    static var playable: [BlinkMode] { [.festive, .wave, .twinkle, .chase, .breathe, .sparks, .candle] }
}

enum Thickness: Int, CaseIterable, Identifiable {
    case thin = 0, medium, lush
    var id: Int { rawValue }
    var title: String { L(["Тонкая", "Средняя", "Пышная"][rawValue]) }
    /// Полная толщина гирлянды от кончика до кончика иголок, доля высоты экрана.
    var fraction: CGFloat { [0.065, 0.095, 0.12][rawValue] }
}

enum Speed: Int, CaseIterable, Identifiable {
    case slow = 0, normal, fast
    var id: Int { rawValue }
    var title: String { L(["Медленно", "Обычно", "Быстро"][rawValue]) }
    var factor: Double { [1.5, 1.0, 0.67][rawValue] }
}

enum Edges: Int, CaseIterable, Identifiable {
    case all = 0, topSides, sidesBottom
    var id: Int { rawValue }
    var title: String { L(["Весь экран", "Верх и бока", "Бока и низ"][rawValue]) }
    var top: Bool { self != .sidesBottom }
    var bottom: Bool { self != .topSides }
}

enum Backdrop: Int, CaseIterable, Identifiable {
    case auto = 0, dark, light
    var id: Int { rawValue }
    var title: String { L(["Авто", "Темный", "Светлый"][rawValue]) }
}

/// Все настройки хранятся в UserDefaults и переживают перезапуск.
/// Читаем только постоянный домен приложения — аргументы запуска настройки не перекрывают.
final class Settings: ObservableObject {
    private let d = UserDefaults.standard
    private let store: [String: Any]
    let changed = PassthroughSubject<Void, Never>()

    @Published var model: String { didSet { save("model", model) } }
    @Published var mode: BlinkMode { didSet { save("mode", mode.rawValue) } }
    @Published var thickness: Thickness { didSet { save("thickness", thickness.rawValue) } }
    @Published var speed: Speed { didSet { save("speed", speed.rawValue) } }
    @Published var brightness: Double { didSet { save("brightness", brightness) } }
    @Published var edges: Edges { didSet { save("edges", edges.rawValue) } }
    @Published var backdrop: Backdrop { didSet { save("backdrop", backdrop.rawValue) } }
    @Published var autoHideFullScreen: Bool { didSet { save("autoHideFullScreen", autoHideFullScreen) } }
    @Published var hideOnCalls: Bool { didSet { save("hideOnCalls", hideOnCalls) } }
    @Published var menuBarIcon: Bool { didSet { save("menuBarIcon", menuBarIcon) } }
    @Published var dockIcon: Bool { didSet { save("dockIcon", dockIcon) } }
    @Published var enabled: Bool { didSet { save("enabled", enabled) } }
    @Published var sign: SignStyle { didSet { save("sign", sign.rawValue) } }
    /// Где горит гирлянда: все экраны, только главный или выбранные.
    @Published var displayMode: DisplayMode { didSet { save("displayMode", displayMode.rawValue) } }
    /// UUID экранов, выключенных в режиме «выбранные». Отключенный монитор остается в списке: вернется с тем же выбором.
    @Published var displaysOff: Set<String> { didSet { save("displaysOff", displaysOff.sorted()) } }
    /// Сохраненный ключ «unlocked» из 1.0; при Store.paidEnabled = false ни на что не влияет.
    @Published var isUnlocked: Bool { didSet { save("unlocked", isUnlocked) } }
    func isLocked(model m: String) -> Bool { Store.paidEnabled && !isUnlocked && !Store.freeModels.contains(m) }
    func isLocked(mode m: BlinkMode) -> Bool { Store.paidEnabled && !isUnlocked && !Store.freeModes.contains(m) }
    var edgesLocked: Bool { Store.paidEnabled && !isUnlocked }
    /// Предпросмотр закрытого — 10 секунд, затем возвращается выбранное.
    private var previewEnd: DispatchWorkItem?
    func preview(mode m: BlinkMode?) {
        if UserDefaults.standard.bool(forKey: "testDebug") {
            FileHandle.standardError.write("\(Date().timeIntervalSince1970) preview mode \(m.map { "\($0.rawValue)" } ?? "nil")\n".data(using: .utf8)!)
        }
        previewEnd?.cancel()
        previewMode = m
        if let m, isLocked(mode: m) { schedulePreviewEnd() }
    }
    func preview(model m: String?) {
        previewEnd?.cancel()
        previewModel = m
        if let m, isLocked(model: m) { schedulePreviewEnd() }
    }
    private func schedulePreviewEnd() {
        let w = DispatchWorkItem { [weak self] in
            if UserDefaults.standard.bool(forKey: "testDebug") { FileHandle.standardError.write("\(Date().timeIntervalSince1970) preview end (10 s)\n".data(using: .utf8)!) }
            self?.previewMode = nil; self?.previewModel = nil
        }
        previewEnd = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: w)
    }
    /// «Тише, пока печатаю»: после 3 с набора мигание плавно уходит в спокойное, через 10 с без набора возвращается.
    @Published var calmWhileTyping: Bool { didSet { save("calmWhileTyping", calmWhileTyping) } }
    /// Огни по контуру выреза камеры (опция, по умолчанию выключено).
    @Published var notchLights: Bool { didSet { save("notchLights", notchLights) } }
    @Published var typingNow = false { didSet { if typingNow != oldValue { changed.send() } } }
    /// «Спокойный режим на 1 час»: до этого времени показывается «Дыхание», потом сам возвращается выбранный режим.
    @Published var calmUntil: Date? { didSet { if !loading && !Settings.isTestRun { d.set(calmUntil, forKey: "calmUntil") }; changed.send() } }
    /// Временное «спрятать до» (1 час / до завтра); не путать с выключателем.
    @Published var hiddenUntil: Date? { didSet { if !loading && !Settings.isTestRun { d.set(hiddenUntil, forKey: "hiddenUntil") }; changed.send() } }
    /// Живой предпросмотр в окне настроек (не сохраняется).
    @Published var previewMode: BlinkMode? { didSet { changed.send() } }
    @Published var previewModel: String? { didSet { changed.send() } }

    var effectiveMode: BlinkMode {
        if let p = previewMode { return p }
        if let c = calmUntil, c > Date() { return isLocked(mode: .breathe) ? .steady : .breathe }
        if calmWhileTyping && typingNow { return isLocked(mode: .breathe) ? .steady : .breathe }
        return isLocked(mode: mode) ? .twinkle : mode
    }
    var effectiveEdges: Edges { edgesLocked ? .all : edges }

    /// Сброс к заводским настройкам (окно и гирлянда меняются сразу).
    func resetToDefaults() {
        if Settings.isTestRun { return }
        if let id = Bundle.main.bundleIdentifier { d.removePersistentDomain(forName: id) }
        d.set(true, forKey: "firstLaunchV3")
        model = "spruce"; mode = BlinkMode.defaultMode; thickness = .medium; speed = .normal; brightness = 0.85
        edges = .all; backdrop = .dark; autoHideFullScreen = true; hideOnCalls = true; menuBarIcon = true
        dockIcon = false; enabled = true; sign = .none; calmUntil = nil; hiddenUntil = nil; calmWhileTyping = true
        notchLights = false; displayMode = .all; displaysOff = []
    }
    static let removedModels: Set<String> = ["lightfur", "fur"]
    var effectiveModel: String { previewModel ?? (isLocked(model: model) ? "spruce" : model) }

    /// Пока идет загрузка (в т. ч. тестовые ключи запуска), ничего не сохраняем.
    private var loading = true

    /// Тестовый запуск (-test…, -backdropTest): ничего не пишет в настройки пользователя
    /// (иначе -testToggle сохранил бы «выключено»).
    static let isTestRun = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-test") || $0 == "-backdropTest" }

    private func save(_ k: String, _ v: Any) {
        guard !loading else { return }
        if Settings.isTestRun { changed.send(); return }
        d.set(v, forKey: k)
        changed.send()
    }

    var firstLaunchDone: Bool {
        get { store["firstLaunchV3"] as? Bool ?? false }
        set { if !Settings.isTestRun { d.set(newValue, forKey: "firstLaunchV3") } }
    }
    var batteryHintShown: Bool {
        get { d.bool(forKey: "batteryHintShown") }
        set { if !Settings.isTestRun { d.set(newValue, forKey: "batteryHintShown") } }
    }

    init() {
        // Переименование Warmwire → Glowrim: один раз переносим настройки из старого домена (com.warmwire.prototype)
        let id = Bundle.main.bundleIdentifier ?? "com.glowrim.app"
        if id != "com.warmwire.prototype", d.object(forKey: "migratedFromWarmwire") == nil {
            if (d.persistentDomain(forName: id) ?? [:]).isEmpty, let old = d.persistentDomain(forName: "com.warmwire.prototype") {
                for (k, v) in old { d.set(v, forKey: k) }
            }
            d.set(true, forKey: "migratedFromWarmwire")
        }
        store = d.persistentDomain(forName: id) ?? [:]
        let s = store
        // Моделей «Мех света» и «Пихта и мех света» больше нет — выбор переводим на модель по умолчанию
        let savedModel = s["model"] as? String ?? "spruce"
        model = Settings.removedModels.contains(savedModel) ? "spruce" : savedModel
        mode = BlinkMode(rawValue: s["mode"] as? Int ?? BlinkMode.defaultMode.rawValue) ?? BlinkMode.defaultMode
        thickness = Thickness(rawValue: s["thickness"] as? Int ?? 1) ?? .medium
        speed = Speed(rawValue: s["speed"] as? Int ?? 1) ?? .normal
        brightness = s["brightness"] as? Double ?? 0.85
        edges = Edges(rawValue: s["edges"] as? Int ?? 0) ?? .all
        backdrop = Backdrop(rawValue: s["backdrop"] as? Int ?? 1) ?? .dark
        autoHideFullScreen = s["autoHideFullScreen"] as? Bool ?? true
        hideOnCalls = s["hideOnCalls"] as? Bool ?? true
        menuBarIcon = s["menuBarIcon"] as? Bool ?? true
        dockIcon = s["dockIcon"] as? Bool ?? false     // фоновой утилите значок в Dock не нужен (виден, пока открыто окно)
        enabled = s["enabled"] as? Bool ?? true
        hiddenUntil = s["hiddenUntil"] as? Date
        sign = SignStyle(rawValue: s["sign"] as? Int ?? SignStyle.none.rawValue) ?? .none
        calmUntil = s["calmUntil"] as? Date
        calmWhileTyping = s["calmWhileTyping"] as? Bool ?? true
        notchLights = s["notchLights"] as? Bool ?? false
        displayMode = DisplayMode(rawValue: s["displayMode"] as? Int ?? 0) ?? .all
        displaysOff = Set(s["displaysOff"] as? [String] ?? [])
        isUnlocked = s["unlocked"] as? Bool ?? true
        // Проверка/съемка: явные переопределения только через -test* аргументы, без записи в настройки.
        let a = UserDefaults.standard
        if a.object(forKey: "testMode") != nil, let bm = BlinkMode(rawValue: a.integer(forKey: "testMode")) { mode = bm }
        if let m = a.string(forKey: "testModel") { model = m }
        if a.object(forKey: "testThickness") != nil, let th = Thickness(rawValue: a.integer(forKey: "testThickness")) { thickness = th }
        if a.object(forKey: "testBackdrop") != nil, let bd = Backdrop(rawValue: a.integer(forKey: "testBackdrop")) { backdrop = bd }
        if a.object(forKey: "testEdges") != nil, let e = Edges(rawValue: a.integer(forKey: "testEdges")) { edges = e }
        if a.object(forKey: "testNotch") != nil { notchLights = a.bool(forKey: "testNotch") }
        if a.object(forKey: "testSign") != nil, let sg = SignStyle(rawValue: a.integer(forKey: "testSign")) { sign = sg }
        if a.object(forKey: "unlocked") != nil && s["unlocked"] == nil { isUnlocked = a.bool(forKey: "unlocked") }
        if a.object(forKey: "testUnlocked") != nil { isUnlocked = a.bool(forKey: "testUnlocked") }
        if a.object(forKey: "testEnabled") != nil { enabled = a.bool(forKey: "testEnabled"); hiddenUntil = nil }
        loading = false
    }
}
