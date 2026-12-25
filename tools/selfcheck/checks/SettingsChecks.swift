import AppKit
import SwiftUI

@MainActor func settingsChecks() {
    Check.group("Настройки и интерфейс")
    storageChecks()
    displayChoiceChecks()
    placementChecks()
    previewChecks()
    keyChecks()
    menuChecks()
    windowChecks()
    wordChecks()
}

/// Свой домен настроек в папке сборки: настройки пользователя не читаются и не меняются.
private func temporarySuite() -> String {
    NSTemporaryDirectory() + "glowrim-check-\(UUID().uuidString)"
}
@MainActor private func withSuite(_ values: [String: Any] = [:], _ f: (String) -> Void) {
    let suite = temporarySuite()
    if !values.isEmpty { UserDefaults(suiteName: suite)?.setPersistentDomain(values, forName: suite) }
    f(suite)
    UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(atPath: suite + ".plist")
}
private func snapshot(_ s: Settings) -> [String] {
    ["model \(s.model)", "mode \(s.mode)", "thickness \(s.thickness)", "speed \(s.speed)", "brightness \(s.brightness)", "edges \(s.edges)",
     "backdrop \(s.backdrop)", "fullScreen \(s.autoHideFullScreen)", "calls \(s.hideOnCalls)", "menuBar \(s.menuBarIcon)", "dock \(s.dockIcon)",
     "enabled \(s.enabled)", "sign \(s.sign)", "typing \(s.calmWhileTyping)", "notch \(s.notchLights)", "displays \(s.displayMode)",
     "off \(s.displaysOff.sorted())", "names \(s.displayNames)", "toggleKey \(s.toggleKey)", "settingsKey \(s.settingsKey)",
     "calm \(s.calmUntil?.timeIntervalSince1970 ?? 0)", "hidden \(s.hiddenUntil?.timeIntervalSince1970 ?? 0)"]
}

@MainActor private func storageChecks() {
    withSuite { suite in
        let fresh = snapshot(Settings(suite: suite))
        let a = Settings(suite: suite)
        a.model = "cedar"; a.mode = .wave; a.thickness = .lush; a.speed = .fast; a.brightness = 0.4; a.edges = .topSides; a.backdrop = .light
        a.autoHideFullScreen = false; a.hideOnCalls = false; a.menuBarIcon = false; a.dockIcon = true; a.enabled = false; a.sign = .neon
        a.calmWhileTyping = false; a.notchLights = true; a.displayMode = .chosen; a.displaysOff = ["A", "B"]; a.displayNames = ["A": "DELL"]
        a.toggleKey = .ctrlOptCmdL; a.settingsKey = .off
        a.calmUntil = Date(timeIntervalSince1970: 4_000_000_000); a.hiddenUntil = Date(timeIntervalSince1970: 4_100_000_000)
        let want = snapshot(a), got = snapshot(Settings(suite: suite))
        for (i, w) in want.enumerated() {
            Check.equal("после перезапуска: \(w)", got[i], w)
            Check.ok("проверка меняет значение: \(w)", w != fresh[i])
        }
        a.previewMode = .festive; a.previewModel = "fir"
        Check.equal("предпросмотр не сохраняется", snapshot(Settings(suite: suite)), want)
        UserDefaults(suiteName: suite)?.set(true, forKey: "launchAtLogin")
        a.resetToDefaults()
        Check.ok("сброс не меняет запуск при входе", UserDefaults(suiteName: suite)?.bool(forKey: "launchAtLogin") == true)
        Check.equal("сброс возвращает исходные", snapshot(a), fresh)
        Check.equal("сброс переживает перезапуск", snapshot(Settings(suite: suite)), fresh)
        Check.ok("после сброса приветствие не повторяется", Settings(suite: suite).firstLaunchDone)
    }
    withSuite(["model": "lightfur", "mode": 7, "brightness": 40.0, "thickness": 9, "displayMode": 8, "toggleKey": 3, "settingsKey": 99, "speed": "x"]) { suite in
        let s = Settings(suite: suite)
        Check.equal("чужие значения: модель", s.model, "spruce")
        Check.equal("чужие значения: «Случайно» стало «Новогодней»", s.mode, .festive)
        Check.equal("чужие значения: яркость", s.brightness, 1.0)
        Check.equal("чужие значения: толщина", s.thickness, .medium)
        Check.equal("чужие значения: экраны", s.displayMode, .all)
        Check.equal("чужие значения: сочетание не из списка", s.toggleKey, .ctrlOptCmdG)
        Check.equal("чужие значения: неизвестное сочетание", s.settingsKey, .ctrlOptCmdComma)
        Check.equal("чужие значения: скорость", s.speed, .normal)
    }
    Check.equal("список моделей совпадает с ресурсами", Set(Assets().models.map(\.id)), Settings.models)
    withSuite { suite in
        let s = Settings(suite: suite)
        s.hiddenUntil = Date().addingTimeInterval(600)
        Check.ok("спрятана на время: выключатель выключен", !s.switchedOn && s.enabled)
        s.setSwitched(true)
        Check.ok("выключатель снимает «спрятать на время»", s.switchedOn && s.hiddenUntil == nil)
        GarlandStatus.shared.reasonText = "созвон"; GarlandStatus.shared.visible = false
        Check.ok("спряталась сама: выключатель остается включенным", s.switchedOn)
        s.setSwitched(false)
        Check.ok("и его можно выключить", !s.switchedOn && GarlandStatus.shared.note(s) == nil)
        GarlandStatus.shared.reasonText = nil; GarlandStatus.shared.visible = true
    }
}

@MainActor private func displayChoiceChecks() {
    let a = Fake.display("A", 1728, 1117, main: true, safeTop: 32), b = Fake.display("B", x: 1728, 1920, 1080), c = Fake.display("C", x: -1920, 1920, 1080)
    let all = [a, b, c]
    func lit(_ s: Settings, _ d: [DisplayInfo]) -> [String] { DisplaySelection.active(d, mode: s.displayMode, off: s.displaysOff).map(\.id) }
    withSuite { suite in
        let s = Settings(suite: suite)
        s.setDisplay("B", on: false, among: all)
        Check.equal("из «всех» выключили B: горят остальные", lit(s, all), ["A", "C"])
        Check.equal("режим стал «выбранные»", s.displayMode, .chosen)
        s.setDisplay("A", on: false, among: [a, c])
        Check.equal("B отключен, выключили A: выбор для B на месте", s.displaysOff, ["A", "B"])
        Check.equal("B вернулся выключенным", lit(s, all), ["C"])
        s.displayMode = .main
        s.setDisplay("C", on: true, among: all)
        Check.equal("из «только главного» включили C: горят A и C", lit(s, all), ["A", "C"])
        s.setDisplay("A", on: false, among: all); s.setDisplay("C", on: false, among: all)
        GarlandStatus.shared.displays = all
        Check.equal("не горит нигде: в окне сказано почему", GarlandStatus.shared.note(s), L("Выключена на всех экранах"))
        GarlandStatus.shared.displays = [a]
        Check.equal("не горит на единственном экране", GarlandStatus.shared.note(s), L("Выключена на этом экране"))
        s.displaysOff = ["B", "X", "Y"]
        let rows = DisplayRow.list(displays: [a, c], mode: .chosen, off: s.displaysOff, names: ["B": "DELL", "Y": "LG"])
        Check.equal("список: подключенные, затем запомненные с именем", rows.map(\.id), ["A", "C", "B", "Y"])
        Check.equal("список: кто горит", rows.map(\.on), [true, true, false, false])
        Check.ok("режим «на всех»: отключенных в списке нет", DisplayRow.list(displays: [a], mode: .all, off: ["B"], names: ["B": "DELL"]).count == 1)
        GarlandStatus.shared.displays = []
    }
    let r = DisplayMap.rects([CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: -100, y: 100, width: 100, height: 100)], in: CGSize(width: 400, height: 100))
    Check.equal("схема: экран выше и левее нарисован выше и левее", r, [CGRect(x: 200, y: 50, width: 50, height: 50), CGRect(x: 150, y: 0, width: 50, height: 50)])
}

private func placementChecks() {
    typealias P = WindowPlacement
    let ideal = CGSize(width: 660, height: 754)
    let visible: [(String, CGRect)] = [
        ("MacBook 14", CGRect(x: 0, y: 70, width: 1512, height: 879)), ("крупный масштаб 1024×665", CGRect(x: 0, y: 60, width: 1024, height: 572)),
        ("1280×720", CGRect(x: 0, y: 0, width: 1280, height: 695)), ("слева, отрицательный x", CGRect(x: -1920, y: -200, width: 1920, height: 1055)),
        ("сверху", CGRect(x: 100, y: 1117, width: 2560, height: 1415)), ("повернутый 1080×1920", CGRect(x: 1728, y: -400, width: 1080, height: 1895))]
    for (name, v) in visible {
        let f = P.frame(ideal: ideal, visible: v)
        Check.ok("\(name): окно целиком в видимой области", v.contains(f))
        Check.ok("\(name): по центру", abs(f.midX - v.midX) <= 1 && abs(f.midY - v.midY) <= 1)
        Check.equal("\(name): высота", f.height, min(754, v.height - 16))
        for p in [CGRect(x: v.minX - 300, y: v.minY - 200, width: 660, height: 754), CGRect(x: v.maxX - 340, y: v.maxY - 400, width: 660, height: 754)] {
            Check.ok("\(name): сдвинутое за край возвращается целиком", v.contains(P.frame(ideal: ideal, visible: v, previous: p)))
        }
    }
    let v = visible[0].1, moved = CGRect(x: 40, y: 120, width: 660, height: 754)
    Check.equal("окно передвинули: открывается там же", P.frame(ideal: ideal, visible: v, previous: moved), moved)
    Check.equal("позвали с другого экрана: окно там, по центру", P.frame(ideal: ideal, visible: visible[4].1, previous: moved), P.frame(ideal: ideal, visible: visible[4].1))
    let screens = [CGRect(x: 0, y: 0, width: 1512, height: 982), CGRect(x: 0, y: 982, width: 1920, height: 1080), CGRect(x: -1920, y: 0, width: 1920, height: 1080)]
    Check.equal("указатель на верхней кромке верхнего экрана", P.index(of: CGPoint(x: 700, y: 2062), in: screens), 1)
    Check.equal("указатель на стыке экранов по высоте: нижний", P.index(of: CGPoint(x: 700, y: 982), in: screens), 0)
    Check.equal("указатель на верхней кромке левого экрана", P.index(of: CGPoint(x: -5, y: 1080), in: screens), 2)
    Check.equal("указатель вне экранов", P.index(of: CGPoint(x: 5000, y: 5000), in: screens), nil)
}

@MainActor private func previewChecks() {
    withSuite { suite in
        let s = Settings(suite: suite), h = HoverPreview(s)
        func wait(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        h.hover(.model("fir"), inside: true, selected: false)
        Check.ok("наведение: сразу ничего", s.previewModel == nil)
        wait(0.3); Check.equal("наведение: модель через 0,2 с", s.previewModel, "fir")
        h.hover(.model("fir"), inside: false, selected: false); h.hover(.mode(.wave), inside: true, selected: false)
        wait(0.3); Check.ok("с модели сразу на режим: модель снята, режим виден", s.previewModel == nil && s.previewMode == .wave)
        h.hover(.mode(.chase), inside: true, selected: false); h.hover(.mode(.wave), inside: false, selected: false)
        wait(0.3); Check.equal("приход раньше ухода: виден новый режим", s.previewMode, .chase)
        h.hover(.mode(.steady), inside: true, selected: true)
        wait(0.05); Check.ok("на выбранной плитке предпросмотра нет", s.previewMode == nil)
        h.hover(.model("cedar"), inside: true, selected: false); h.stop()
        wait(0.3); Check.ok("окно закрыли: отложенный предпросмотр не сработал", s.previewModel == nil)
    }
}

@MainActor private func keyChecks() {
    Check.equal("сочетания в списках без повторов", Set((KeyCombo.toggleChoices + KeyCombo.settingsChoices).filter { $0 != .off }.map(\.symbols)).count, 5)
    func system(_ code: Int, _ mods: Int, _ on: Bool = true) -> [[String: Any]] {
        [["kHISymbolicHotKeyCode": code, "kHISymbolicHotKeyModifiers": mods, "kHISymbolicHotKeyEnabled": on]]
    }
    let g = KeyCombo.ctrlOptCmdG
    Check.ok("занято macOS", HotKeys.takenBySystem(g, system: system(g.keyCode, g.carbonModifiers)))
    Check.ok("в macOS выключено", !HotKeys.takenBySystem(g, system: system(g.keyCode, g.carbonModifiers, false)))
    Check.ok("другие модификаторы", !HotKeys.takenBySystem(g, system: system(g.keyCode, KeyCombo.ctrlOptShiftG.carbonModifiers)))
    Check.ok("системный список читается", !HotKeys.systemKeys().isEmpty)
}

@MainActor private func menuChecks() {
    let three = [Fake.display("A", 1728, 1117, main: true), Fake.display("B", x: 1728, 1920, 1080), Fake.display("C", x: -1920, 1920, 1080)]
    withSuite { suite in
        let s = Settings(suite: suite), mb = MenuBuilder(settings: s, models: Assets().models) {}
        func item(_ m: NSMenu, _ sel: Selector) -> NSMenuItem? { m.items.first { $0.action == sel } }
        GarlandStatus.shared.displays = [three[0]]
        let one = mb.quickMenu(includeQuit: true).items.count
        GarlandStatus.shared.displays = three
        let menu = mb.quickMenu(includeQuit: true)
        Check.equal("пункт «Экраны» только при нескольких мониторах", menu.items.count, one + 1)
        let sub = menu.items.compactMap(\.submenu).last!
        Check.equal("подменю: три режима и три экрана", sub.items.filter { !$0.isSeparatorItem }.count, 6)
        mb.toggleDisplay(sub.items[5])
        Check.equal("подменю: экран выключен", s.displaysOff, ["B"])
        Check.equal("подпись клавиш в меню", item(menu, #selector(MenuBuilder.toggleEnabled))?.keyEquivalent, "g")
        s.toggleKey = .off
        Check.equal("без клавиш подписи нет", item(mb.quickMenu(includeQuit: true), #selector(MenuBuilder.toggleEnabled))?.keyEquivalent, "")
        let hour = item(menu, #selector(MenuBuilder.hideHour))!
        Check.ok("спрятать на час можно", mb.validateMenuItem(hour))
        s.enabled = false
        Check.ok("гирлянда выключена: прятать на час нечего", !mb.validateMenuItem(hour))
        // строка состояния освобождается вместе с меню
        weak var row: NSView?
        autoreleasepool { row = mb.quickMenu(includeQuit: true).items[0].view; Check.ok("строка состояния есть", row != nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        Check.ok("строка состояния не остается в памяти", row == nil)
        let v = StatusRowView()
        v.update(text: L("Спрятана: полноэкранное приложение") + L("Спрятана: полноэкранное приложение"), on: true)
        v.layoutSubtreeIfNeeded()
        let label = v.subviews.compactMap { $0 as? NSTextField }.first!
        Check.ok("длинная причина помещается в строку меню", label.frame.width >= label.intrinsicContentSize.width - 1)
        GarlandStatus.shared.displays = []
    }
    Check.ok("значок в Dock: нет значка в меню", AppDelegate.needsDockIcon(chosen: false, menuIconVisible: false, settingsOpen: false))
    Check.ok("значок в Dock: в меню виден, окна закрыты", !AppDelegate.needsDockIcon(chosen: false, menuIconVisible: true, settingsOpen: false))
}

/// Каждая русская строка интерфейса есть в английском словаре, «ё» нет. Исходники читаются из текущей папки.
private func wordChecks() {
    let dir = "Sources/Warmwire/"
    guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { Check.ok("исходники найдены", false); return }
    let literal = try! NSRegularExpression(pattern: "\\bLF?\\(\"((?:[^\"\\\\]|\\\\.)*)\"")
    let list = try! NSRegularExpression(pattern: "\\bL\\(\\[([^\\]]*)\\]"), quoted = try! NSRegularExpression(pattern: "\"([^\"]*)\"")
    var used = Set(Assets().models.map(\.title))
    for f in files where f.hasSuffix(".swift") {
        guard let t = try? String(contentsOfFile: dir + f, encoding: .utf8) else { continue }
        let ns = t as NSString, all = NSRange(location: 0, length: ns.length)
        for m in literal.matches(in: t, range: all) { used.insert(ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "\\n", with: "\n")) }
        for m in list.matches(in: t, range: all) {
            let s = ns.substring(with: m.range(at: 1))
            for q in quoted.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)) { used.insert((s as NSString).substring(with: q.range(at: 1))) }
        }
    }
    Check.ok("строки интерфейса найдены", used.count > 100)
    Check.equal("строки без перевода", used.filter { Loc.en[$0] == nil }.sorted(), [])
    Check.equal("буква «ё»", Loc.en.keys.filter { $0.lowercased().contains("\u{451}") }.sorted(), [])
    Check.equal("место вставки есть в обоих языках", Loc.en.filter { $0.key.contains("%@") != $0.value.contains("%@") }.map(\.key), [])
}

/// Контроллер подписан на питание Mac и, как в программе, живет до выхода.
@MainActor private var keptAlive: AppDelegate?

/// Настоящее окно настроек, созданное, но не показанное: размер, поведение и доступность.
@MainActor private func windowChecks() {
    let app = AppDelegate()
    app.garland = GarlandController(settings: app.settings)
    keptAlive = app
    let w = app.makeSettingsWindow()
    Check.ok("окно не показано", !w.isVisible)
    Check.ok("окно приходит на текущий рабочий стол", w.collectionBehavior.contains(.moveToActiveSpace))
    for (name, v) in [("обычный", CGRect(x: 0, y: 0, width: 1512, height: 879)), ("низкий", CGRect(x: 0, y: 60, width: 1024, height: 572))] {
        app.place(w, ideal: SettingsView.idealSize, visible: v, keepPosition: false)
        w.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        Check.ok("\(name) экран: окно целиком на экране (\(w.frame))", v.contains(w.frame))
        Check.equal("\(name) экран: содержимое по размеру окна", w.contentView?.frame.width, SettingsView.idealSize.width)
    }
    // Элементы управления, как их видит VoiceOver: у каждого есть имя
    // SwiftUI строит дерево доступности, только когда его просят, как это делает VoiceOver
    let enhanced = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
    NSApp.accessibilitySetValue(true as NSNumber, forAttribute: enhanced)
    defer { NSApp.accessibilitySetValue(false as NSNumber, forAttribute: enhanced) }
    let roles: Set<NSAccessibility.Role> = [.button, .checkBox, .slider, .popUpButton, .radioButton, .radioGroup]
    for tab in SettingsTab.allCases {
        GarlandStatus.shared.settingsTab = tab
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        w.contentView?.layoutSubtreeIfNeeded()
        var found = 0, unnamed: [String] = [], chosen: [String] = []
        func walk(_ e: Any, _ depth: Int) {
            guard depth < 40, let o = e as? NSObject else { return }
            func value(_ s: String) -> Any? { o.responds(to: NSSelectorFromString(s)) ? o.perform(NSSelectorFromString(s))?.takeUnretainedValue() : nil }
            if let r = value("accessibilityRole") as? String, roles.contains(NSAccessibility.Role(rawValue: r)) {
                found += 1
                let names = ["accessibilityLabel", "accessibilityTitle"].compactMap { value($0) as? String }.filter { !$0.isEmpty }
                if names.isEmpty && value("accessibilityTitleUIElement") == nil { unnamed.append(r) }
                if value("accessibilityValue") as? String == L("Выбрано") { chosen += names }
            }
            if value("accessibilityRole") as? String == NSAccessibility.Role.scrollBar.rawValue { return }      // стрелки полосы прокрутки, системные
            for c in value("accessibilityChildren") as? [Any] ?? [] { walk(c, depth + 1) }
        }
        if let v = w.contentView { walk(v, 0) }
        Check.ok("\(tab): элементы управления видны VoiceOver", found > 3)
        Check.equal("\(tab): элементы без имени", unnamed, [])
        if tab == .garland { Check.equal("выбранные вид и режим названы", chosen.count, 2) }
    }
    GarlandStatus.shared.settingsTab = .garland
    w.close()
}
