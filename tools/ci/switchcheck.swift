import AppKit

// Выключатель гирлянды с настоящими окнами, внутри одного процесса с кодом приложения: важна яркость огней, а не только наличие окон.
// ТОЛЬКО на машине GitHub Actions: окна видны на экране. Запуск: tools/ci/displaycheck.sh
let env = ProcessInfo.processInfo.environment
guard env["GITHUB_ACTIONS"] == "true", env["RUNNER_ENVIRONMENT"] == "github-hosted" else { print("Отказ: только на машине GitHub Actions."); exit(64) }
setvbuf(stdout, nil, _IOLBF, 0)
var bad = 0
func check(_ name: String, _ ok: Bool, _ note: String) { print("  \(ok ? "ок  " : "СБОЙ")  \(name): \(note)"); if !ok { bad += 1 } }

/// Экраны, Dock и низ раскладки глазами кода программы, из свежего процесса. Окон не открывает. Рамки с осью y вниз.
@MainActor func probe() {
    let settings = Settings(), dock = DockContents.read(), all = DisplayInfo.current()
    let slots = DisplayPlan.slots(all: all, metrics: Assets().pieces(for: settings.effectiveModel).metrics, edges: settings.effectiveEdges,
                                  thickness: settings.thickness, dock: { DockInfo.make(display: $0, contents: dock) })
    let top = DisplayInfo.mainHeight
    func down(_ r: CGRect) -> [Double] { [r.minX, top - r.maxY, r.width, r.height].map { Double($0) } }
    let out: [[String: Any]] = slots.map { s in
        let bottom = s.layout.strips.filter { $0.side == .bottom }.flatMap(\.segments).map { [Double($0.from), Double($0.to)] }
        let space = s.display.colorSpace?.name.map { $0 as String } ?? "свой профиль"
        return ["id": Int(s.display.displayID), "frame": down(s.display.frame), "visible": down(s.display.visibleFrame), "scale": Double(s.display.scale),
                "color": space, "dockSide": s.dock.side, "dockLength": Double(s.dock.length), "bottom": bottom]
    }
    let data = try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
    print("PROBE " + String(data: data, encoding: .utf8)!)
}

/// Настройки одни на все мониторы: меняем каждую и сверяем все экраны между собой. want — сколько экранов подключено.
@MainActor func everywhere(_ want: Int) {
    let settings = Settings()
    settings.enabled = true; settings.mode = .steady; settings.autoHideFullScreen = false; settings.hideOnCalls = false
    settings.model = "spruce"; settings.thickness = .medium; settings.edges = .all; settings.sign = .none
    let garland = GarlandController(settings: settings)
    garland.rebuild()
    func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func ids() -> Set<ObjectIdentifier> { Set(garland.screens.map { ObjectIdentifier($0) }) }
    /// На каждом экране свой ответ; настройка общая, если ответ один и тот же и верный.
    func same<T: Equatable>(_ name: String, _ expected: T, _ value: (ScreenGarland) -> T) {
        let got = garland.screens.map(value)
        check("\(name), экранов \(want)", got.count == want && got.allSatisfy { $0 == expected }, "\(got)")
    }
    func ratio(_ g: ScreenGarland) -> Double { Double(g.layout.thickness / min(g.display.frame.width, g.display.frame.height)) }

    pump(4)
    check("гирлянда на всех экранах", garland.screens.count == want, "экранов \(garland.screens.count) из \(want): \(garland.screens.map { "\(Int($0.display.frame.width))×\(Int($0.display.frame.height))" })")
    for t in Thickness.allCases {
        settings.thickness = t; pump(1.2)
        let r = garland.screens.map(ratio), spread = (r.max() ?? 1) - (r.min() ?? 0)
        check("толщина «\(t.title)»: одна доля короткой стороны", garland.screens.count == want && spread < 0.003, r.map { String(format: "%.4f", $0) }.joined(separator: ", "))
    }
    settings.thickness = .medium; pump(1.2)
    for e in Edges.allCases {
        settings.edges = e; pump(1.2)
        same("края «\(e.title)»: верх", e.top) { g in g.layout.strips.contains { $0.side == .top } }
        // нижняя полоса рядом с широким Dock пропадает по замыслу, поэтому лишней она быть не должна, а отсутствие здесь не судим
        if !e.bottom { same("края «\(e.title)»: низа нет", false) { g in g.layout.strips.contains { $0.side == .bottom } } }
    }
    settings.edges = .all; pump(1.2)
    var before = ids()
    settings.model = "whitesnow"; pump(1.5)
    check("модель сменилась на всех экранах", garland.screens.count == want && ids().isDisjoint(with: before), "пересобрано \(ids().subtracting(before).count) из \(want)")
    before = ids()
    settings.brightness = 0.3; pump(0.8)
    same("яркость 0,3", true) { g in !g.lightHolders.isEmpty && g.lightHolders.allSatisfy { abs($0.opacity - 0.3) < 0.01 } }
    settings.brightness = 0.85; pump(0.5)
    settings.mode = .breathe; pump(2.5)
    // «Дыхание» идет от общего такта: в один миг средняя яркость экранов близка, у ровного света она не менялась бы
    func mean(_ g: ScreenGarland) -> Double { g.units.isEmpty ? 0 : g.units.map { Double($0.ember.opacity) }.reduce(0, +) / Double(g.units.count) }
    var moved = [Double](repeating: 0, count: garland.screens.count), first = garland.screens.map(mean)
    for _ in 0..<40 { pump(0.1); for (i, v) in garland.screens.map(mean).enumerated() where i < moved.count { moved[i] = max(moved[i], abs(v - first[i])) } }
    first = garland.screens.map(mean)
    let shifts = moved.map { String(format: "%.2f", $0) }.joined(separator: ", ")
    if garland.reduceMotion {
        // macOS просит меньше движения: свет обязан стоять, а смену режима по яркости здесь не увидеть
        check("«Уменьшить движение»: свет неподвижен на всех экранах", moved.count == want && moved.allSatisfy { $0 < 0.005 }, shifts)
        print("  не проверено  режим сменился на всех экранах: на машине включено «Уменьшить движение»")
    } else { check("режим сменился на всех экранах", moved.count == want && moved.allSatisfy { $0 > 0.05 }, shifts) }
    let gap = (first.max() ?? 1) - (first.min() ?? 0)
    check("свет идет одним тактом", first.count == want && gap < 0.15, String(format: "расхождение средней яркости %.2f", gap))
    settings.mode = .steady
    let plain = garland.screens.map(\.panels.count)
    settings.sign = .neon; pump(1.5)
    let added = zip(garland.screens.map(\.panels.count), plain).map { $0 - $1 }
    check("надпись на каждом экране", added.count == want && added.allSatisfy { $0 == 1 }, "добавилось окон \(added)")
    settings.sign = .none; pump(1.2)
    settings.enabled = false; pump(2.5)
    same("выключатель гасит", 0) { g in g.panels.filter { $0.isVisible }.count }
    settings.enabled = true; pump(3)
    same("выключатель зажигает", true) { g in g.panels.allSatisfy { $0.isVisible } && mean(g) > 0.5 }
}

@MainActor func run() {
    let settings = Settings()
    settings.enabled = true; settings.mode = .steady; settings.autoHideFullScreen = false; settings.hideOnCalls = false
    let garland = GarlandController(settings: settings)
    garland.rebuild()
    func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    /// Самая темная десятая часть огней и доля видимых окон.
    func state() -> (light: Double, windows: Int) {
        let l = garland.screens.flatMap { $0.units.map { Double($0.ember.opacity) } }.sorted()
        return (l.isEmpty ? 0 : l.prefix(max(1, l.count / 10)).reduce(0, +) / Double(max(1, l.count / 10)),
                garland.screens.flatMap(\.panels).filter { $0.isVisible && $0.alphaValue > 0.5 }.count)
    }
    func lit(_ name: String) { let s = state(); check(name, s.light > 0.5 && s.windows > 0, String(format: "яркость %.2f, окон %d", s.light, s.windows)) }
    func dark(_ name: String) { let s = state(); check(name, s.windows == 0, "окон \(s.windows)") }

    pump(4); lit("после запуска огни горят")
    for (name, offByWindow, onByWindow) in [("выключили в окне, включили клавишами", true, false), ("выключили и включили в окне", true, true),
                                            ("выключили клавишами, включили в окне", false, true), ("выключили и включили клавишами", false, false)] {
        GarlandController.viaSwitch = offByWindow
        settings.enabled = false
        pump(3); dark("\(name): спрятана")
        GarlandController.viaSwitch = onByWindow
        settings.enabled = true
        pump(4); lit("\(name): огни снова горят")
    }
    // не дождались конца гашения
    GarlandController.viaSwitch = true; settings.enabled = false; pump(0.7)
    GarlandController.viaSwitch = false; settings.enabled = true; pump(4); lit("включили посреди гашения: огни горят")
    for _ in 0..<6 { settings.enabled.toggle(); pump(0.08) }
    pump(4); lit("шесть быстрых нажатий: огни горят")
}

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if args.contains("--probe") { NSApplication.shared.setActivationPolicy(.prohibited); probe(); exit(0) }
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.finishLaunching()
    if let i = args.firstIndex(of: "--screens"), i + 1 < args.count, let n = Int(args[i + 1]) { everywhere(n) } else { run() }
    print(bad == 0 ? "ИТОГ: ок" : "ИТОГ: сбоев \(bad)")
    exit(bad == 0 ? 0 : 1)
}
