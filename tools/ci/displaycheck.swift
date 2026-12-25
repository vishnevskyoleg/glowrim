import AppKit

// Проверка собранного приложения с настоящими окнами и виртуальными мониторами. ТОЛЬКО на машине GitHub Actions:
// вне ее программа выходит до первого обращения к экрану. Приложение запускается отдельным процессом, проверка смотрит на него
// снаружи, через список окон macOS. Чего машина не умеет, помечается «не проверено», а не «ок».
// Запуск: tools/ci/displaycheck.sh <Glowrim.app> <папка отчета>
setvbuf(stdout, nil, _IOLBF, 0)
let env = ProcessInfo.processInfo.environment
guard env["GITHUB_ACTIONS"] == "true", env["RUNNER_ENVIRONMENT"] == "github-hosted" else {
    print("Отказ: проверка меняет мониторы и показывает окна, поэтому запускается только на машине GitHub Actions.")
    exit(64)
}
guard CommandLine.arguments.count > 2 else { print("displaycheck <Glowrim.app> <папка отчета>"); exit(64) }
let appPath = CommandLine.arguments[1], outDir = CommandLine.arguments[2]

enum Result: String { case ok = "ок", bad = "СБОЙ", skipped = "не проверено" }
struct Row { var name: String; var result: Result; var note: String }
var rows: [Row] = []
func report(_ name: String, _ result: Result, _ note: String = "") {
    rows.append(Row(name: name, result: result, note: note))
    print("  \(result.rawValue)  \(name)\(note.isEmpty ? "" : ": \(note)")")
}

func pump(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
func wait(_ limit: Double, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(limit)
    while Date() < end { if done() { return true }; pump(0.1) }
    return done()
}

// MARK: мониторы

/// Мониторы без зеркальных копий, как их видит AppKit; ось y переведена вниз.
func monitors() -> [Monitor] {
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    func down(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
    return NSScreen.screens.compactMap { s in
        guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return Monitor(id: n.uint32Value, frame: down(s.frame), visible: down(s.visibleFrame), name: s.localizedName)
    }
}

final class Virtual {
    let display: CGVirtualDisplay
    var id: CGDirectDisplayID { display.displayID }

    init?(name: String, serial: UInt32, width: UInt32, height: UInt32, hiDPI: Bool = false) {
        let d = CGVirtualDisplayDescriptor()
        d.name = name
        d.vendorID = 0x6757; d.productID = 0x0001; d.serialNum = serial      // постоянные номера: у экрана тот же UUID после переподключения
        d.maxPixelsWide = 5120; d.maxPixelsHigh = 5120
        d.sizeInMillimeters = CGSize(width: Double(width) * 0.27, height: Double(height) * 0.27)
        d.redPrimary = CGPoint(x: 0.64, y: 0.33); d.greenPrimary = CGPoint(x: 0.30, y: 0.60)
        d.bluePrimary = CGPoint(x: 0.15, y: 0.06); d.whitePoint = CGPoint(x: 0.3127, y: 0.3290)
        d.queue = .main
        guard let v = CGVirtualDisplay(descriptor: d) else { return nil }
        display = v
        guard set(width: width, height: height, hiDPI: hiDPI), v.displayID != 0 else { return nil }
        guard wait(10, until: { monitors().contains { $0.id == v.displayID } }) else { return nil }
    }

    /// Размер в пунктах; при hiDPI точек вдвое больше. rotation — номер поворота закрытого API (1 = 90°).
    @discardableResult func set(width: UInt32, height: UInt32, hiDPI: Bool = false, rotation: UInt32 = 0) -> Bool {
        let s = CGVirtualDisplaySettings()
        let k: UInt32 = hiDPI ? 2 : 1
        s.hiDPI = hiDPI ? 1 : 0
        s.rotation = rotation
        s.modes = [CGVirtualDisplayMode(width: width * k, height: height * k, refreshRate: 60)]
        return display.apply(s)
    }
}

/// Подключенные виртуальные мониторы по номеру. Монитор живет, пока на него есть ссылка, поэтому она одна и только здесь.
var plugged: [UInt32: Virtual] = [:]

func configure(_ body: (CGDisplayConfigRef?) -> Void) -> Bool {
    var c: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&c) == .success else { return false }
    body(c)
    return CGCompleteDisplayConfiguration(c, .forSession) == .success
}
func move(_ id: CGDirectDisplayID, _ x: Int, _ y: Int) -> Bool { configure { CGConfigureDisplayOrigin($0, id, Int32(x), Int32(y)) } }

// MARK: приложение

struct Panel: Equatable { var number: Int; var frame: CGRect }
var app = Process()

func launch() -> Bool {
    app = Process()
    app.executableURL = URL(fileURLWithPath: appPath + "/Contents/MacOS/Glowrim")
    app.arguments = ["-testNoSettings", "YES", "-testLang", "en"]
    do { try app.run() } catch { print("не запустилось: \(error)"); return false }
    return wait(20) { !panels().isEmpty }
}

/// Видимые окна гирлянды: свой уровень на один ниже Dock.
func panels() -> [Panel] {
    let level = Int(CGWindowLevelForKey(.dockWindow)) - 1
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w in
        guard (w[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier, (w[kCGWindowLayer as String] as? Int) == level,
              (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01, let b = w[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: b) else { return nil }
        return Panel(number: w[kCGWindowNumber as String] as? Int ?? 0, frame: r)
    }
}

func shot(_ name: String) {
    let n = max(1, monitors().count), p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x"] + (1...n).map { "\(outDir)/\(name)-\($0).png" }
    try? p.run()
    let end = Date().addingTimeInterval(10)
    while p.isRunning && Date() < end { pump(0.05) }
    if p.isRunning { p.terminate() }
}

/// Ждет, пока набор окон станет верным, затем 2 с следит, что окна больше не пересоздаются.
func expect(_ name: String, lit: Set<UInt32>? = nil, picture: Bool = true) {
    let ms = monitors()
    let want = lit ?? Set(ms.map(\.id))
    func problems() -> [String] { PanelRules.problems(panels: panels().map(\.frame), monitors: monitors(), lit: want) }
    let start = Date()
    let good = wait(15) { problems().isEmpty }
    let took = Date().timeIntervalSince(start)
    guard good else {
        report(name, .bad, problems().joined(separator: "; "))
        print("    мониторы: \(monitors().map { "\($0.id) \(PanelRules.text($0.frame))" })\n    окна: \(panels().map { PanelRules.text($0.frame) })")
        shot("СБОЙ-\(rows.count)")
        return
    }
    let before = Set(panels().map(\.number))
    var broken: [String] = []
    _ = wait(2) { broken = problems(); return !broken.isEmpty }
    let after = Set(panels().map(\.number))
    let note = String(format: "экранов %d, окон %d, за %.1f с", ms.count, after.count, took)
    if !broken.isEmpty { report(name, .bad, "набор сломался после успеха: " + broken.joined(separator: "; ")) }
    else if before != after { report(name, .bad, "окна пересозданы без причины; \(note)") }
    else { report(name, .ok, note) }
    if picture { shot(String(format: "%02d", rows.count)) }
}

func finish() -> Never {
    if app.isRunning { app.terminate(); _ = wait(5) { !app.isRunning } }
    let bad = rows.filter { $0.result == .bad }.count, skipped = rows.filter { $0.result == .skipped }.count
    var md = "### Окна и мониторы, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n\n| Сценарий | Результат | Подробности |\n|---|---|---|\n"
    for r in rows { md += "| \(r.name) | \(r.result.rawValue) | \(r.note.replacingOccurrences(of: "|", with: "/")) |\n" }
    md += "\nПрошло \(rows.count - bad - skipped), сбоев \(bad), не проверено \(skipped).\n"
    try? md.write(toFile: outDir + "/окна.md", atomically: true, encoding: .utf8)
    if let s = env["GITHUB_STEP_SUMMARY"], let h = FileHandle(forWritingAtPath: s) { h.seekToEndOfFile(); h.write(Data(md.utf8)); h.closeFile() }
    if skipped > 0 { print("::warning::Окна и мониторы: не проверено сценариев \(skipped)") }
    print("ИТОГ: сбоев \(bad), не проверено \(skipped)")
    exit(bad == 0 ? 0 : 1)
}

// MARK: сценарии

NSApplication.shared.setActivationPolicy(.regular)
NSApp.finishLaunching()
pump(1)
guard !monitors().isEmpty else { report("Экран машины", .skipped, "графического сеанса нет"); finish() }
print("мониторы: \(monitors().map { "\($0.id) \($0.name) \(PanelRules.text($0.frame))" })")

guard launch() else { report("Запуск приложения", .bad, "окна гирлянды не появились за 20 с"); finish() }
expect("Один экран после запуска")
let home = panels().map(\.frame)
let mainID = CGMainDisplayID(), mainFrame = CGDisplayBounds(CGMainDisplayID())

fullScreen(on: mainID, "один экран")
displayScenarios()
secondCopy()
expect("В конце снова один экран")
report("Окна вернулись на прежние места", PanelRules.same(home, panels().map(\.frame)) ? .ok : .bad)
app.terminate()
report("После выхода окон нет", wait(5) { !app.isRunning && panels().isEmpty } ? .ok : .bad)
report("Гирлянда не забирает фокус у активной программы", .skipped, "проверяется вживую")
finish()

func plug(_ serial: UInt32, _ name: String, _ width: UInt32, _ height: UInt32) -> CGDirectDisplayID? {
    autoreleasepool { plugged[serial] = Virtual(name: name, serial: serial, width: width, height: height) }
    return plugged[serial]?.id
}
func unplug(_ serial: UInt32) -> Bool {
    guard let id = plugged[serial]?.id else { return false }
    autoreleasepool { _ = plugged.removeValue(forKey: serial) }
    return wait(10) { !monitors().contains { $0.id == id } }
}
@discardableResult func mode(_ width: UInt32, _ height: UInt32, hiDPI: Bool = false, rotation: UInt32 = 0) -> Bool {
    plugged[1]?.set(width: width, height: height, hiDPI: hiDPI, rotation: rotation) ?? false
}
func screen(_ id: CGDirectDisplayID) -> NSScreen? {
    NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
}
func scale(_ id: CGDirectDisplayID) -> CGFloat { screen(id)?.backingScaleFactor ?? 0 }
func uuidOf(_ id: CGDirectDisplayID) -> String {
    CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "нет"
}

func displayScenarios() {
    guard let a = plug(1, "Test A", 1920, 1080) else {
        report("Виртуальные мониторы", .skipped, "машина их не создала, сценарии с несколькими экранами пропущены")
        return
    }
    expect("Подключен второй экран")
    arrange(a); resize(a); mirror(a); threeScreens(a); burst(a); reconnect(a)
}

func arrange(_ a: CGDirectDisplayID) {
    for (name, x, y) in [("слева", -1920, 0), ("сверху", 0, -1080), ("снизу", 0, Int(mainFrame.height)), ("справа со сдвигом вверх", Int(mainFrame.width), -300)] {
        guard move(a, x, y) else { report("Второй экран \(name)", .skipped, "macOS не приняла расположение"); continue }
        // macOS вправе подвинуть экран, чтобы края соприкасались, поэтому в отчете фактическое начало
        _ = wait(5) { CGDisplayBounds(a).origin == CGPoint(x: x, y: y) }
        let at = CGDisplayBounds(a).origin
        expect("Второй экран \(name), начало (\(Int(at.x)), \(Int(at.y)))")
    }
}

func resize(_ a: CGDirectDisplayID) {
    if mode(1280, 720), wait(8, until: { CGDisplayBounds(a).width == 1280 }) { expect("Смена разрешения на 1280×720") }
    else { report("Смена разрешения", .skipped, "режим не применился") }
    if mode(1600, 900, hiDPI: true), wait(8, until: { scale(a) == 2 }) { expect("Масштаб 2x рядом с масштабом \(Int(scale(mainID)))x") }
    else { report("Масштаб 2x", .skipped, "режим HiDPI не применился") }
    if mode(1920, 1080, rotation: 1), wait(8, until: { CGDisplayRotation(a) != 0 }) { expect("Поворот на \(Int(CGDisplayRotation(a)))°") }
    else { report("Поворот настройкой экрана", .skipped, "macOS поворот не применила") }
    if mode(1080, 1920), wait(8, until: { CGDisplayBounds(a).height == 1920 }) { expect("Вертикальный экран 1080×1920") }
    else { report("Вертикальный экран", .skipped, "режим не применился") }
    mode(1920, 1080)
    _ = wait(8) { CGDisplayBounds(a).width == 1920 }
}

func mirror(_ a: CGDirectDisplayID) {
    guard configure({ CGConfigureDisplayMirrorOfDisplay($0, a, mainID) }), wait(8, until: { monitors().count == 1 }) else {
        report("Видеоповтор", .skipped, "macOS не включила"); return
    }
    expect("Видеоповтор: один набор окон")
    _ = configure { CGConfigureDisplayMirrorOfDisplay($0, a, kCGNullDirectDisplay) }
    if wait(8, until: { monitors().count == 2 }) { expect("Видеоповтор выключен") } else { report("Видеоповтор выключен", .skipped, "экран не вернулся") }
}

func threeScreens(_ a: CGDirectDisplayID) {
    guard plug(2, "Test B", 2560, 1440) != nil else { report("Три экрана", .skipped, "третий экран не создался"); return }
    expect("Три экрана")
    fullScreen(on: a, "на втором из трех")
    let w = Int32(mainFrame.width)
    if configure({ c in CGConfigureDisplayOrigin(c, a, 0, 0); CGConfigureDisplayOrigin(c, mainID, 1920, 0) }), wait(8, until: { CGMainDisplayID() == a }) {
        expect("Главным стал другой экран")
        _ = configure { c in CGConfigureDisplayOrigin(c, mainID, 0, 0); CGConfigureDisplayOrigin(c, a, w, 0) }
        if wait(8, until: { CGMainDisplayID() == mainID }) { expect("Главный экран прежний") } else { report("Главный экран прежний", .skipped, "macOS не вернула") }
    } else { report("Смена главного экрана", .skipped, "macOS не приняла") }
    if unplug(2) { expect("Третий экран отключен") } else { report("Третий экран отключен", .skipped, "экран не исчез") }
}

/// Быстрые повторные события: набор окон должен остаться одинарным.
func burst(_ a: CGDirectDisplayID) {
    var most = 0
    for i in 0..<5 {
        mode(i % 2 == 0 ? 1280 : 1920, i % 2 == 0 ? 720 : 1080)
        let end = Date().addingTimeInterval(0.4)
        while Date() < end { most = max(most, panels().count); pump(0.05) }
    }
    _ = wait(8) { CGDisplayBounds(a).width == 1280 }
    expect("Пять смен режима подряд, больше всего окон сразу \(most)")
    mode(1920, 1080)
    _ = wait(8) { CGDisplayBounds(a).width == 1920 }
}

func reconnect(_ a: CGDirectDisplayID) {
    let uuid = uuidOf(a)
    guard unplug(1) else { report("Отключение и повторное подключение", .skipped, "экран не исчез"); return }
    expect("Второй экран отключен")
    guard let again = plug(1, "Test A", 1920, 1080) else { report("Повторное подключение", .skipped, "экран не создался"); return }
    let same = uuidOf(again) == uuid
    report("UUID экрана после переподключения", same ? .ok : .skipped, same ? "прежний" : "macOS выдала другой")
    expect("Тот же экран подключен снова")
    if !unplug(1) { report("Отключение в конце", .skipped, "экран не исчез") }
}

/// Настоящий полный экран macOS: гирлянда прячется только на этом экране, потом возвращается.
func fullScreen(on id: CGDirectDisplayID, _ place: String) {
    guard let v = screen(id)?.visibleFrame else { return }
    let rest = Set(monitors().map(\.id)).subtracting([id])
    let w = NSWindow(contentRect: NSRect(x: v.midX - 300, y: v.midY - 200, width: 600, height: 400),
                     styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.collectionBehavior = [.fullScreenPrimary]
    w.makeKeyAndOrderFront(nil)
    pump(0.5)
    w.toggleFullScreen(nil)
    guard wait(8, until: { w.styleMask.contains(.fullScreen) }) else { report("Полный экран, \(place)", .skipped, "macOS не перевела окно"); w.close(); return }
    pump(1.5)
    expect("Полный экран, \(place)", lit: rest)
    w.toggleFullScreen(nil)
    _ = wait(8) { !w.styleMask.contains(.fullScreen) }
    pump(1.5); w.close()
    expect("Полный экран закрыт, \(place)")
}

/// Вторая копия должна сама завершиться, а первая остаться с тем же набором окон.
func secondCopy() {
    let p = Process()
    p.executableURL = app.executableURL; p.arguments = app.arguments
    guard (try? p.run()) != nil else { report("Вторая копия", .skipped, "не запустилась"); return }
    let left = wait(10) { !p.isRunning }
    if !left { p.terminate() }
    report("Вторая копия завершается сама", left && app.isRunning ? .ok : .bad)
}
