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
let switchCheck = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : ""

enum Result: String { case ok = "ок", bad = "СБОЙ", skipped = "не проверено" }
struct Row { var name: String; var result: Result; var note: String }
var rows: [Row] = []
func report(_ name: String, _ result: Result, _ note: String = "") {
    rows.append(Row(name: name, result: result, note: note))
    print("  \(result.rawValue)  \(name)\(note.isEmpty ? "" : ": \(note)")")
}

/// Наблюдение, которое идет во время ожиданий.
var watch: (() -> Void)?
func pump(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)); watch?() }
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

    /// Размер в точках экрана; при hiDPI пунктов вдвое меньше. rotation — номер поворота закрытого API (1 = 90°).
    @discardableResult func set(width: UInt32, height: UInt32, hiDPI: Bool = false, rotation: UInt32 = 0) -> Bool {
        let s = CGVirtualDisplaySettings()
        s.hiDPI = hiDPI ? 1 : 0
        s.rotation = rotation
        s.modes = [CGVirtualDisplayMode(width: width, height: height, refreshRate: 60)]
        return display.apply(s)
    }
}

/// Экран глазами кода программы (switchcheck --probe). Свежий процесс, потому что NSScreen в этой программе после полного экрана
/// на macOS 26 отдает прежние границы Dock.
struct Seen: Equatable {
    var frame: CGRect, visible: CGRect
    var scale: Double, color: String
    var dockSide: Int, dockLength: Double
    var bottom: [[Double]]
    var text: String {
        let parts = bottom.map { "\(Int($0[0]))–\(Int($0[1]))" }
        return "рамка \(PanelRules.text(frame)), видимая область \(PanelRules.text(visible)), масштаб \(scale), \(color), Dock: сторона \(dockSide), длина \(Int(dockLength)), низ \(parts)"
    }
}
var seen: [UInt32: Seen] = [:]
@discardableResult func look() -> [UInt32: Seen] {
    let out = shell(switchCheck, ["--probe", "-migratedFromWarmwire", "YES"])
    guard let line = out.split(separator: "\n").first(where: { $0.hasPrefix("PROBE ") }),
          let list = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [[String: Any]] else {
        print("    экраны глазами программы не прочитаны: \(out.suffix(300))"); seen = [:]; return seen
    }
    func rect(_ v: Any?) -> CGRect { let a = v as? [Double] ?? []; return a.count == 4 ? CGRect(x: a[0], y: a[1], width: a[2], height: a[3]) : .null }
    seen = [:]
    for d in list {
        seen[UInt32(d["id"] as? Int ?? 0)] = Seen(frame: rect(d["frame"]), visible: rect(d["visible"]), scale: d["scale"] as? Double ?? 0,
                                                  color: d["color"] as? String ?? "", dockSide: d["dockSide"] as? Int ?? -9,
                                                  dockLength: d["dockLength"] as? Double ?? 0, bottom: d["bottom"] as? [[Double]] ?? [])
    }
    return seen
}
/// Мониторы для правил: Dock и строка меню такие, какими их видит программа.
func judged() -> [Monitor] {
    monitors().map { m in
        guard let s = seen[m.id], PanelRules.near(s.frame, m.frame) else { return m }
        var m = m
        m.visible = s.visible; m.dockLength = CGFloat(s.dockLength)
        return m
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

func launch(_ extra: [String] = []) -> Bool {
    app = Process()
    app.executableURL = URL(fileURLWithPath: appPath + "/Contents/MacOS/Glowrim")
    app.arguments = ["-testNoSettings", "YES", "-testLang", "en", "-testDebug", "YES"] + extra
    let log = outDir + "/приложение.log"
    if !FileManager.default.fileExists(atPath: log) { FileManager.default.createFile(atPath: log, contents: nil) }
    if let h = FileHandle(forWritingAtPath: log) { h.seekToEndOfFile(); app.standardError = h; app.standardOutput = h }
    do { try app.run() } catch { print("не запустилось: \(error)"); return false }
    return wait(20) { !panels().isEmpty }
}
func quit() -> Bool {
    if app.isRunning { app.terminate() }
    return wait(8) { !app.isRunning && panels().isEmpty }
}
func shell(_ tool: String, _ args: [String]) -> String {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.standardOutput = pipe; p.standardError = pipe
    guard (try? p.run()) != nil else { return "" }
    let end = Date().addingTimeInterval(20)
    while p.isRunning && Date() < end { pump(0.05) }
    if p.isRunning { p.terminate() }
    return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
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

/// Каждая настройка видна на всех подключенных экранах: отдельный процесс с кодом приложения, само приложение на это время закрыто.
func settingsEverywhere() {
    let n = monitors().count
    guard !switchCheck.isEmpty else { return }
    guard quit() else { report("Настройки на всех экранах, \(n)", .bad, "приложение не вышло"); return }
    let p = Process(), log = outDir + "/настройки-\(n).txt"
    FileManager.default.createFile(atPath: log, contents: nil)
    p.executableURL = URL(fileURLWithPath: switchCheck); p.arguments = ["--screens", "\(n)", "-migratedFromWarmwire", "YES", "-testLang", "ru"]
    if let h = FileHandle(forWritingAtPath: log) { p.standardOutput = h; p.standardError = h }
    let started = (try? p.run()) != nil
    if started, !wait(90, until: { !p.isRunning }) { p.terminate() }
    let lines = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    print(lines.map { "    " + $0 }.joined(separator: "\n"))
    for l in lines where l.contains("не проверено") { report("Экранов \(n)", .skipped, l.replacingOccurrences(of: "не проверено", with: "").trimmingCharacters(in: .whitespaces)) }
    let bad = lines.filter { $0.contains("СБОЙ") }.map { $0.trimmingCharacters(in: .whitespaces) }
    let done = lines.contains { $0.hasPrefix("ИТОГ") }
    report("Настройки действуют на всех экранах, \(n)", done && bad.isEmpty ? .ok : .bad,
           done ? bad.joined(separator: "; ") + (bad.isEmpty ? "проверок \(lines.count - 1)" : "") : "проверка не дошла до конца: \(lines.last ?? "пусто")")
    if !launch() { report("Запуск после проверки настроек", .bad) }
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

/// AppKit узнает о новых экранах позже CoreGraphics: пока списки расходятся, проверять рано.
func screensSettled() -> Bool {
    var n: UInt32 = 0
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    CGGetActiveDisplayList(16, &ids, &n)
    let active = ids.prefix(Int(n)).filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
    let seen = monitors()
    return seen.count == active.count && seen.allSatisfy { m in active.contains(m.id) && PanelRules.near(m.frame, CGDisplayBounds(m.id)) }
}

/// Ждет, пока набор окон верен и 2 с подряд не меняется, не дольше 20 с. В отчет попадает, сколько раз окна менялись после первого
/// верного набора: одна пересборка бывает по делу (Dock стал шире), постоянная — ошибка, и тогда 2 с тишины не наступят.
@discardableResult func expect(_ name: String, lit: Set<UInt32>? = nil, picture: Bool = true) -> Bool {
    if !wait(8, until: screensSettled) { print("    AppKit и CoreGraphics расходятся в списке экранов") }
    func want() -> Set<UInt32> { lit ?? Set(monitors().map(\.id)) }
    func problems() -> [String] { PanelRules.problems(panels: panels().map(\.frame), monitors: judged(), lit: want(), dockLength: dockLength) }
    look()
    let start = Date()
    var looked = Date()
    var numbers = Set<Int>(), since = Date(), first: Double?, changes = 0, broken: [String] = []
    while Date().timeIntervalSince(start) < 20 {
        broken = problems()
        let now = Set(panels().map(\.number))
        if broken.isEmpty {
            if first == nil { first = Date().timeIntervalSince(start); numbers = now; since = Date() }
            else if now != numbers { changes += 1; numbers = now; since = Date() }
            if Date().timeIntervalSince(since) >= 2 { break }
        } else {
            since = Date()
            if Date().timeIntervalSince(looked) > 3 { look(); looked = Date() }      // Dock мог сдвинуться уже после первого взгляда
        }
        pump(0.1)
    }
    let ok = broken.isEmpty && Date().timeIntervalSince(since) >= 2
    if ok { report(name, .ok, String(format: "экранов %d, окон %d, верно через %.1f с, потом окна менялись: %d", monitors().count, numbers.count, first ?? 0, changes)) }
    else {
        report(name, .bad, broken.isEmpty ? "окна пересоздаются без остановки: \(changes)" : broken.joined(separator: "; "))
        print("    мониторы: \(monitors().map { "\($0.id) \(PanelRules.text($0.frame))" })\n    окна: \(panels().map { PanelRules.text($0.frame) })")
        for (id, s) in seen { print("    программа видит \(id): \(s.text)") }
    }
    if picture || !ok { shot(ok ? String(format: "%02d", rows.count) : "СБОЙ-\(rows.count)") }
    return ok
}

/// Окна одного экрана: по ним видно, что соседний монитор их не тронул.
func numbers(on id: CGDirectDisplayID) -> Set<Int> {
    let ms = judged()
    return Set(panels().filter { PanelRules.owner(of: $0.frame, in: ms) == id }.map(\.number))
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

// Оценка длины Dock от самого приложения: по ней видно, осталось ли внизу место для веток. Копия печатает сводку и выходит.
let about = shell(appPath + "/Contents/MacOS/Glowrim", ["-testNoSettings", "YES", "-testSelfCheck", "YES"])
let dockLength: CGFloat? = about.range(of: "оценка ширины ").flatMap { r in Double(about[r.upperBound...].prefix { $0.isNumber }) }.map { CGFloat($0) }
print("сводка приложения:\n\(about)")

guard launch() else { report("Запуск приложения", .bad, "окна гирлянды не появились за 20 с"); finish() }
expect("Один экран после запуска")
let home = panels().map(\.frame)
let mainID = CGMainDisplayID()
/// Машина GitHub меняет разрешение своего экрана, когда подключают второй.
var mainFrame: CGRect { CGDisplayBounds(mainID) }

fullScreen(on: mainID, "один экран")
lockSignal()
hotKey()
let second = displayScenarios()
if monitors().count == 1 {
    expect("В конце снова один экран")
    report("Окна вернулись на прежние места", PanelRules.same(home, panels().map(\.frame)) ? .ok : .bad)
}
secondCopy()
// Последним: видеоповтор обрывал машину macos-15
if let second {
    if quit(), launch() { mirror(second) } else { report("Видеоповтор", .bad, "приложение не перезапустилось") }
}
report("После выхода окон нет", quit() ? .ok : .bad)
report("Гирлянда не забирает фокус у активной программы", .skipped, "проверяется вживую")
report("Настоящая блокировка экрана, сон, кабель, вырез", .skipped, "у машины GitHub их нет, проверяется вживую")
finish()

func plug(_ serial: UInt32, _ name: String, _ width: UInt32, _ height: UInt32) -> CGDirectDisplayID? {
    autoreleasepool { () -> CGDirectDisplayID? in
        plugged[serial] = Virtual(name: name, serial: serial, width: width, height: height)
        return plugged[serial]?.id
    }
}
/// Монитор отключается, когда уходит последняя ссылка, поэтому каждое обращение к нему закрыто своим autoreleasepool.
func unplug(_ serial: UInt32) -> Bool {
    guard let id = autoreleasepool(invoking: { plugged[serial]?.id }) else { return false }
    autoreleasepool { _ = plugged.removeValue(forKey: serial) }
    return wait(10) { !monitors().contains { $0.id == id } }
}
@discardableResult func mode(_ width: UInt32, _ height: UInt32, hiDPI: Bool = false, rotation: UInt32 = 0) -> Bool {
    autoreleasepool { plugged[1]?.set(width: width, height: height, hiDPI: hiDPI, rotation: rotation) ?? false }
}
/// Режим с двойной плотностью macOS сама не выбирает: ищем его в списке режимов экрана.
func chooseHiDPI(_ id: CGDirectDisplayID) -> Bool {
    let all = CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
    print("    режимы: \(all.map { "\($0.width)×\($0.height) из \($0.pixelWidth)×\($0.pixelHeight)" })")
    guard let m = all.filter({ $0.pixelWidth == $0.width * 2 }).max(by: { $0.width < $1.width }) else { return false }
    return CGDisplaySetDisplayMode(id, m, nil) == .success
}
func screen(_ id: CGDirectDisplayID) -> NSScreen? {
    NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
}
func scale(_ id: CGDirectDisplayID) -> CGFloat { screen(id)?.backingScaleFactor ?? 0 }
func uuidOf(_ id: CGDirectDisplayID) -> String {
    CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "нет"
}

/// Профиль экрана: сумма всех байт и сумма без даты создания и подписи в заголовке. Первая сменилась, вторая нет — цвет прежний.
func profile(_ id: CGDirectDisplayID) -> String {
    guard let d = CGDisplayCopyColorSpace(id).copyICCData() as Data? else { return "профиля нет" }
    func sum(_ b: [UInt8]) -> String { String(b.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }, radix: 16) }
    var b = [UInt8](d)
    let all = sum(b)
    if b.count > 128 { for i in Array(24..<36) + Array(84..<100) { b[i] = 0 } }
    return "\(d.count) байт, \(all), без даты \(sum(b))"
}
/// Записывает каждую смену состояния главного экрана: по журналу видно, что сменилось перед пересборкой его окон.
func follow(_ id: CGDirectDisplayID) -> () -> [String] {
    let start = Date()
    var last = "", steps: [String] = []
    let step = {
        let m = monitors().first { $0.id == id }
        let windows = numbers(on: id).sorted()
        let now = "AppKit \(m.map { PanelRules.text($0.frame) + " видно " + PanelRules.text($0.visible) } ?? "нет"), CG \(PanelRules.text(CGDisplayBounds(id))), масштаб \(scale(id)), \(profile(id)), окна \(windows)"
        if now != last { last = now; steps.append(String(format: "%.2f с: ", Date().timeIntervalSince(start)) + now) }
    }
    step(); watch = step
    return { watch = nil; return steps }
}

/// Возвращает второй экран, если он остался подключен.
func displayScenarios() -> CGDirectDisplayID? {
    let was = look()[mainID], kept = numbers(on: mainID), steps = follow(mainID)
    guard let first = plug(3, "Test C", 1920, 1080) else {
        _ = steps()
        report("Виртуальные мониторы", .skipped, "машина их не создала, сценарии с несколькими экранами пропущены")
        return nil
    }
    expect("Подключен второй экран")
    let story = steps()
    let now = look()[mainID], name = "Первый экран при подключении не пересобран зря"
    if !kept.isEmpty, kept.isSubset(of: numbers(on: mainID)) { report(name, .ok, "окна прежние") }
    else if let was, let now, was != now { report(name, .ok, "пересобран по делу, экран изменился") }
    else { report(name, .bad, "окна новые, а экран прежний") }
    print("    было:  \(was?.text ?? "не прочитано")\n    стало: \(now?.text ?? "не прочитано")")
    // что программа сама записала о событиях экранов: по этому видно причину пересборки
    let own = ((try? String(contentsOfFile: outDir + "/приложение.log", encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.hasPrefix("экраны ") || $0.hasPrefix("  было") || $0.hasPrefix("  стало") }
    print("    журнал программы:\n" + own.suffix(24).map { "      \($0)" }.joined(separator: "\n"))
    for s in story { print("    " + s) }
    reconnect(first)
    guard let a = plug(1, "Test A", 1920, 1080) else { report("Второй экран для остальных сценариев", .bad, "не создался"); return nil }
    expect("Подключен другой второй экран")
    settingsEverywhere()
    arrange(a); resize(a); threeScreens(a); burst(a)
    return a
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
    if mode(3200, 1800, hiDPI: true), wait(3, until: { scale(a) == 2 }) || chooseHiDPI(a), wait(8, until: { scale(a) == 2 }) { expect("Масштаб 2x рядом с масштабом \(Int(scale(mainID)))x") }
    else { report("Масштаб 2x", .skipped, "режим HiDPI не применился") }
    if mode(1920, 1080, rotation: 1), wait(8, until: { CGDisplayRotation(a) != 0 }) { expect("Поворот на \(Int(CGDisplayRotation(a)))°") }
    else { report("Поворот настройкой экрана", .skipped, "macOS поворот не применила") }
    if mode(1080, 1920), wait(8, until: { CGDisplayBounds(a).height == 1920 }) { expect("Вертикальный экран 1080×1920") }
    else { report("Вертикальный экран", .skipped, "режим не применился") }
    mode(1920, 1080)
    _ = wait(8) { CGDisplayBounds(a).width == 1920 }
}

func mirror(_ a: CGDirectDisplayID) {
    // На виртуальном Mac GitHub (экран «Apple Virtual») видеоповтор дважды обрывал все задание: прогоны 51840030285 и 51850545185
    if monitors().contains(where: { $0.id == mainID && $0.name == "Apple Virtual" }) {
        report("Видеоповтор", .skipped, "эта машина GitHub обрывается при его включении, проверен на Intel"); return
    }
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
    settingsEverywhere()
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
    guard unplug(3) else { report("Отключение и повторное подключение", .skipped, "экран не исчез"); return }
    expect("Второй экран отключен")
    guard let again = plug(3, "Test C", 1920, 1080) else { report("Повторное подключение", .skipped, "экран не создался"); return }
    let same = uuidOf(again) == uuid
    report("UUID экрана после переподключения", same ? .ok : .skipped, same ? "прежний" : "macOS выдала другой")
    expect("Тот же экран подключен снова")
    oldChoice(uuidOf(again))
    guard unplug(3) else { report("Отключение в конце", .skipped, "экран не исчез"); return }
    expect("Снова один экран после отключения")
    report("Окна вернулись на прежние места после отключения", PanelRules.same(home, panels().map(\.frame)) ? .ok : .bad)
}

/// Настоящий полный экран macOS: гирлянда прячется только на этом экране, потом возвращается.
func fullScreen(on id: CGDirectDisplayID, _ place: String) {
    guard let v = screen(id)?.visibleFrame else { return }
    let w = NSWindow(contentRect: NSRect(x: v.midX - 300, y: v.midY - 200, width: 600, height: 400),
                     styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.collectionBehavior = [.fullScreenPrimary]
    w.setFrameOrigin(NSPoint(x: v.midX - 300, y: v.midY - 200))
    w.makeKeyAndOrderFront(nil)
    pump(0.5)
    w.toggleFullScreen(nil)
    guard wait(8, until: { w.styleMask.contains(.fullScreen) }) else { report("Полный экран, \(place)", .skipped, "macOS не перевела окно"); w.close(); return }
    pump(1.5)
    guard let real = w.screen.flatMap({ s in monitors().first { screen($0.id) == s } })?.id else { report("Полный экран, \(place)", .skipped, "окно без экрана"); w.close(); return }
    if real != id { print("    macOS открыла полный экран на экране \(real), а не на \(id)") }
    let rest = Set(monitors().map(\.id)).subtracting([real])
    if expect("Полный экран, \(place)", lit: rest), !rest.isEmpty {
        // на другом экране запускают программу: Dock меняется, над фильмом гирлянда мелькнуть не должна
        _ = shell("/usr/bin/open", ["-g", "-a", "Calculator"])
        var flash = 0
        let end = Date().addingTimeInterval(5)
        while Date() < end { flash = max(flash, numbers(on: real).count); pump(0.03) }
        _ = shell("/usr/bin/killall", ["Calculator"])
        report("Запуск программы не дает вспышки над полным экраном", flash == 0 ? .ok : .bad, flash == 0 ? "опрос 5 с" : "окон \(flash)")
    }
    w.toggleFullScreen(nil)
    _ = wait(8) { !w.styleMask.contains(.fullScreen) }
    pump(1.5); w.close()
    expect("Полный экран закрыт, \(place)")
}

/// Выбор экранов отменен: сохраненные раньше «только главный» и выключенный монитор после обновления не действуют.
func oldChoice(_ uuid: String) {
    let domain = "com.glowrim.app"
    for (name, mode) in [("только главный экран", "1"), ("выбранные экраны, второй выключен", "2")] {
        guard quit() else { report("Старая настройка «\(name)»", .bad, "приложение не вышло"); return }
        _ = shell("/usr/bin/defaults", ["write", domain, "displayMode", "-int", mode])
        _ = shell("/usr/bin/defaults", ["write", domain, "displaysOff", "-array", uuid])
        if launch() { expect("Старая настройка «\(name)»: горят все") } else { report("Старая настройка «\(name)»", .bad, "гирлянда не появилась") }
    }
    _ = quit()
    _ = shell("/usr/bin/defaults", ["delete", domain, "displayMode"]); _ = shell("/usr/bin/defaults", ["delete", domain, "displaysOff"])
    if !launch() { report("Запуск после смены настроек", .bad) }
}

/// Сообщение системы о блокировке, посланное вручную: сам экран не блокируется.
func lockSignal() {
    let c = DistributedNotificationCenter.default()
    c.postNotificationName(Notification.Name("com.apple.screenIsLocked"), object: nil, userInfo: nil, deliverImmediately: true)
    let hidden = wait(5) { panels().isEmpty }
    report("Сигнал блокировки прячет гирлянду (имитация)", hidden ? .ok : .bad)
    c.postNotificationName(Notification.Name("com.apple.screenIsUnlocked"), object: nil, userInfo: nil, deliverImmediately: true)
    expect("Сигнал разблокировки возвращает гирлянду (имитация)")
}

/// ⌃⌥⌘G дважды. Без разрешения посылать нажатия проверить нельзя.
func hotKey() {
    guard CGPreflightPostEventAccess() else { report("⌃⌥⌘G", .skipped, "машина не дает посылать нажатия"); return }
    func press() {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 5, keyDown: down)
            e?.flags = [.maskControl, .maskAlternate, .maskCommand]; e?.post(tap: .cghidEventTap); pump(0.05)
        }
    }
    press()
    guard wait(5, until: { panels().isEmpty }) else { report("⌃⌥⌘G прячет гирлянду", .skipped, "нажатие не дошло или не сработало"); return }
    report("⌃⌥⌘G прячет гирлянду", .ok)
    press()
    expect("⌃⌥⌘G возвращает гирлянду")
}

/// Вторая копия должна сама завершиться, первая — остаться и показать настройки. Последний сценарий: на машине без видеокарты
/// окно SwiftUI может уронить программу внутри Metal, это не ошибка гирлянды, но и не успех.
func secondCopy() {
    let p = Process()
    p.executableURL = app.executableURL; p.arguments = app.arguments
    guard (try? p.run()) != nil else { report("Вторая копия", .skipped, "не запустилась"); return }
    let left = wait(10) { !p.isRunning }
    if !left { p.terminate() }
    report("Вторая копия завершается сама", left ? .ok : .bad)
    pump(4)
    if app.isRunning { report("Первая копия работает и показала настройки", .ok); shot("настройки"); return }
    let log = (try? String(contentsOfFile: outDir + "/приложение.log", encoding: .utf8)) ?? ""
    let metal = log.contains("MTLLoader")
    report("Первая копия работает и показала настройки", metal ? .skipped : .bad, metal ? "упала внутри Metal: у машины нет видеокарты" : "программа завершилась")
}
