import AppKit

// Экраны здесь искусственные: проверяется расчет, а не поведение macOS с настоящими мониторами. Окна не показываются.

@MainActor func displayChecks() {
    Check.group("Экраны")
    everyDisplayChecks()
    identityChecks()
    dockSideChecks()
    frameTableChecks()
    planChecks()
    burstChecks()
    controllerChecks()
    sharedSettingsChecks()
    oldChoiceChecks()
}

/// Размеры деталей, близкие к настоящим.
private let metrics = ModelMetrics(hOut: 270, arm: 500, overlap: 149, corner: 560)
private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
private let macbook = Fake.display("A", 1728, 1117, main: true, safeTop: 32)

private func slots(_ all: [DisplayInfo], edges: Edges = .all, thickness: Thickness = .medium,
                   dock: DockContents = DockContents(tile: 48, icons: 12, separators: 2)) -> [DisplaySlot] {
    DisplayPlan.slots(all: all, metrics: metrics, edges: edges, thickness: thickness,
                      dock: { DockInfo.make(display: $0, contents: dock) })
}

// MARK: одна гирлянда на все мониторы

private func everyDisplayChecks() {
    let b = Fake.display("B", x: 1728, y: 37, 1920, 1080, scale: 1), c = Fake.display("C", x: -1440, y: -700, 1440, 2560)
    for all in [[macbook], [macbook, b], [macbook, b, c]] {
        for edges in Edges.allCases {
            for t in Thickness.allCases {
                let got = slots(all, edges: edges, thickness: t), name = "экранов \(all.count), \(edges), \(t)"
                Check.equal("\(name): гирлянда на каждом", got.map(\.id), all.map(\.id))
                for s in got {
                    let short = min(s.display.frame.width, s.display.frame.height)
                    Check.equal("\(name), \(s.id): толщина от короткой стороны", s.layout.thickness, (short * t.fraction).rounded())
                    Check.equal("\(name), \(s.id): края те же", Set(s.layout.strips.map(\.side)), Set(got[0].layout.strips.map(\.side)))
                }
            }
        }
    }
}

// MARK: список экранов macOS

private func identityChecks() {
    var a = macbook, b = Fake.display("B", x: 1728, 1920, 1080), m = Fake.display("M", 1920, 1080)
    a.displayID = 1; b.displayID = 2; m.displayID = 3
    m.mirrorOf = 1
    Check.equal("видеоповтор: один экран на картинку", DisplayInfo.normalized([a, b, m]).map(\.id), ["A", "B"])
    m.mirrorOf = 9
    Check.equal("видеоповтор: источника в списке нет, экран остается", DisplayInfo.normalized([b, m]).map(\.id), ["B", "M"])
    var same = a; same.id = "S"; same.displayID = 4
    Check.equal("видеоповтор: та же рамка", DisplayInfo.normalized([a, same]).map(\.id), ["A"])
    Check.equal("пустой экран отброшен", DisplayInfo.normalized([Fake.display("0", 0, 0), a]).map(\.id), ["A"])
    Check.ok("экранов нет", DisplayInfo.normalized([]).isEmpty)

    var x = Fake.display("Z", x: 0, 1920, 1080), y = Fake.display("Z", x: 1920, 1920, 1080)
    x.displayID = 8; y.displayID = 7
    let ids = DisplayInfo.normalized([x, y])
    Check.equal("одинаковый id: номер не зависит от порядка", ids.map(\.id), ["Z#2", "Z"])
    Check.equal("одинаковый id: порядок обратный", DisplayInfo.normalized([y, x]).map(\.id), ["Z", "Z#2"])
    Check.equal("главный ровно один, если macOS его не назвала", ids.map(\.isMain), [true, false])

    Check.equal("рисунок веток зависит только от id", b.seed, Fake.display("B", x: -500, y: 9, 800, 600).seed)
    Check.ok("у разных экранов рисунок разный", a.seed != b.seed && a.seed >= 0)

    // вырез: встроенный экран стоит не в начале координат, macOS может отдать области в общих координатах или в местных
    let local = DisplayInfo.notchAreas(width: 1728, left: rect(0, 1085, 772, 32), right: rect(956, 1085, 772, 32))
    let global = DisplayInfo.notchAreas(width: 1728, left: rect(3840, 785, 772, 32), right: rect(4796, 785, 772, 32))
    Check.ok("вырез: место экрана на результат не влияет", local?.left == global?.left && local?.right == global?.right)
    Check.equal("вырез от 772 до 956", [local?.left.maxX, local?.right.minX], [772, 956])
    Check.ok("выреза нет", DisplayInfo.notchAreas(width: 1920, left: nil, right: nil) == nil)
}

// MARK: Dock

private func dockSideChecks() {
    let icons = DockContents(tile: 48, icons: 12, separators: 2)
    func side(_ change: (inout CGRect) -> Void) -> Int {
        var d = Fake.display("D", x: -1920, y: 40, 1920, 1080)
        change(&d.visibleFrame)
        return DockInfo.make(display: d, contents: icons).side
    }
    Check.equal("Dock снизу", side { $0.origin.y += 70; $0.size.height -= 70 }, 0)
    Check.equal("Dock слева", side { $0.origin.x += 70; $0.size.width -= 70 }, 1)
    Check.equal("Dock справа", side { $0.size.width -= 70 }, 2)
    Check.equal("Dock на другом экране", side { _ in }, -1)
    Check.equal("скрытый Dock снизу, 4 pt", side { $0.origin.y += 4; $0.size.height -= 4 }, -1)
    Check.equal("скрытый Dock слева, 4 pt", side { $0.origin.x += 4; $0.size.width -= 4 }, -1)
    let narrow = Fake.display("N", 1080, 1920, dock: 70)
    Check.equal("Dock не длиннее экрана", DockInfo.make(display: narrow, contents: DockContents(tile: 128, icons: 40)).length, 1060)
}

// MARK: точные рамки

private struct Want { var id: String; var top, right, bottom, left: CGRect }

private func frameTableChecks() {
    let a = macbook
    let wantA = Want(id: "A", top: rect(0, 943, 1728, 142), right: rect(1582, 0, 146, 1085), bottom: rect(0, 0, 1728, 139), left: rect(0, 0, 146, 1085))
    let right = Fake.display("B", x: 1728, y: 37, 1920, 1080, scale: 1)
    let wantRight = Want(id: "B", top: rect(1728, 953, 1920, 139), right: rect(3505, 37, 143, 1055), bottom: rect(1728, 37, 1920, 137), left: rect(1728, 37, 143, 1055))
    var twin = a; twin.id = "T"
    let table: [(String, [DisplayInfo], [Want])] = [
        ("один MacBook с вырезом", [a], [wantA]),
        ("внешний справа, масштаб 1", [a, right], [wantA, wantRight]),
        ("тот же внешний, масштаб 2", [a, { var d = right; d.scale = 2; d.refresh = 144; return d }()], [wantA, wantRight]),
        ("внешний слева, x отрицательный", [a, Fake.display("B", x: -1920, y: 40, 1920, 1080)], [wantA,
            Want(id: "B", top: rect(-1920, 956, 1920, 139), right: rect(-143, 40, 143, 1055), bottom: rect(-1920, 40, 1920, 137), left: rect(-1920, 40, 143, 1055))]),
        ("внешний сверху", [a, Fake.display("B", x: -96, y: 1117, 1920, 1080)], [wantA,
            Want(id: "B", top: rect(-96, 2033, 1920, 139), right: rect(1681, 1117, 143, 1055), bottom: rect(-96, 1117, 1920, 137), left: rect(-96, 1117, 143, 1055))]),
        ("внешний снизу, y отрицательный", [a, Fake.display("B", x: -400, y: -1440, 2560, 1440)], [wantA,
            Want(id: "B", top: rect(-400, -195, 2560, 170), right: rect(1984, -1440, 176, 1415), bottom: rect(-400, -1440, 2560, 167), left: rect(-400, -1440, 176, 1415))]),
        ("главный 4K, MacBook справа ниже", [Fake.display("B", 3840, 2160, scale: 1, main: true), { var d = Fake.display("A", x: 3840, y: -300, 1728, 1117, safeTop: 32); d.isMain = false; return d }()], [
            Want(id: "B", top: rect(0, 1902, 3840, 233), right: rect(3599, 0, 241, 2135), bottom: rect(0, 0, 3840, 228), left: rect(0, 0, 241, 2135)),
            Want(id: "A", top: rect(3840, 643, 1728, 142), right: rect(5422, -300, 146, 1085), bottom: rect(3840, -300, 1728, 139), left: rect(3840, -300, 146, 1085))]),
        ("крышка закрыта, остался внешний", [Fake.display("B", 2560, 1440, main: true)], [
            Want(id: "B", top: rect(0, 1245, 2560, 170), right: rect(2384, 0, 176, 1415), bottom: rect(0, 0, 2560, 167), left: rect(0, 0, 176, 1415))]),
        ("экран размером с iPad (Sidecar)", [a, Fake.display("S", x: 1728, y: 93, 1366, 1024)], [wantA,
            Want(id: "S", top: rect(1728, 959, 1366, 133), right: rect(2957, 93, 137, 999), bottom: rect(1728, 93, 1366, 131), left: rect(1728, 93, 137, 999))]),
        ("на втором экране нет строки меню", [a, Fake.display("B", x: 1728, y: 37, 1920, 1080, menu: 0)], [wantA,
            Want(id: "B", top: rect(1728, 978, 1920, 139), right: rect(3505, 37, 143, 1080), bottom: rect(1728, 37, 1920, 137), left: rect(1728, 37, 143, 1080))]),
        ("сменилось разрешение: 1920×1080", [Fake.display("B", 1920, 1080, main: true)], [
            Want(id: "B", top: rect(0, 916, 1920, 139), right: rect(1777, 0, 143, 1055), bottom: rect(0, 0, 1920, 137), left: rect(0, 0, 143, 1055))]),
        ("видеоповтор: два экрана с одной картинкой", DisplayInfo.normalized([a, twin]), [wantA]),
        ("экранов нет", [], []),
    ]
    for (name, all, want) in table {
        let got = slots(all)
        Check.equal("\(name): экраны", got.map(\.id), want.map(\.id))
        guard got.count == want.count else { continue }
        for (s, w) in zip(got, want) {
            var byside: [GarlandLayout.Side: CGRect] = [:]
            for st in s.layout.strips { byside[st.side] = st.frame }
            Check.equal("\(name), \(w.id): окон вдоль краев", s.layout.strips.count, 4)
            Check.equal("\(name), \(w.id): верх", byside[.top], w.top)
            Check.equal("\(name), \(w.id): право", byside[.right], w.right)
            Check.equal("\(name), \(w.id): низ", byside[.bottom], w.bottom)
            Check.equal("\(name), \(w.id): лево", byside[.left], w.left)
        }
        cornersFit(name, got)
    }

    // повернутый монитор: толщина по правилу раскладки, края и место точные
    for (name, d) in [("поворот 90°, справа", Fake.display("P", x: 1728, y: -400, 1080, 1920)), ("поворот 90°, слева", Fake.display("P", x: -1440, y: -700, 1440, 2560))] {
        let got = slots([a, d])[1], F = got.layout.thickness, f = d.frame
        let side = F - (0.04 * F).rounded() + 44, top = F - (0.08 * F).rounded() + 44, bottom = F - (0.10 * F).rounded() + 44
        let h = f.height - 25
        let want: [GarlandLayout.Side: CGRect] = [.top: rect(f.minX, f.minY + h - top, f.width, top), .right: rect(f.maxX - side, f.minY, side, h),
                                                  .left: rect(f.minX, f.minY, side, h), .bottom: rect(f.minX, f.minY, f.width, bottom)]
        for st in got.layout.strips { Check.equal("\(name): \(st.side)", st.frame, want[st.side] ?? .null) }
        cornersFit(name, [got])
    }

    // Dock стоит только на своем экране: разрыв в нижней ветке там, на соседнем ветка целая
    let docked = Fake.display("B", x: 1728, y: 37, 2560, 1440, dock: 70)
    let two = slots([a, docked])
    func bottom(_ s: DisplaySlot) -> [GarlandLayout.Segment] { s.layout.strips.first { $0.side == .bottom }?.segments ?? [] }
    Check.equal("Dock на втором: разрыв там", [bottom(two[0]).count, bottom(two[1]).count], [1, 2])
    if bottom(two[1]).count == 2 {
        // 12 значков и 2 разделителя по 48 pt: длина 654,72, зазор 9 с каждой стороны, центр 1280
        Check.ok("Dock на втором: ветка кончается перед ним", abs(bottom(two[1])[0].to - 943.64) < 0.01 && abs(bottom(two[1])[1].from - 1616.36) < 0.01)
    }
    Check.equal("Dock на первом: разрыв там", slots([Fake.display("A", 1728, 1117, main: true, safeTop: 32, dock: 70), right]).map { bottom($0).count }, [2, 1])
    var side = Fake.display("L", x: -2560, 2560, 1440); side.visibleFrame.origin.x += 70; side.visibleFrame.size.width -= 70
    let l = slots([a, side])
    Check.equal("Dock слева на крайнем экране", l.map { $0.layout.strips.first { $0.side == .left }?.segments.count }, [1, 2])
}

/// Каждое окно лежит в своем экране, углы прижаты к краям, строка меню свободна.
private func cornersFit(_ name: String, _ got: [DisplaySlot]) {
    for s in got {
        let f = s.display.frame, topY = f.maxY - s.display.menuBarHeight
        let all = s.layout.strips.map(\.frame) + s.layout.corners.map(\.frame)
        Check.ok("\(name), \(s.id): окна внутри экрана и ниже строки меню", all.allSatisfy { f.contains($0) && $0.maxY <= topY + 0.01 })
        Check.equal("\(name), \(s.id): четыре разных угла", Set(s.layout.corners.map(\.corner.rawValue)).count, 4)
        for c in s.layout.corners {
            let x = c.corner == .topLeft || c.corner == .bottomLeft ? c.frame.minX - f.minX : c.frame.maxX - f.maxX
            let y = c.corner == .topLeft || c.corner == .topRight ? c.frame.maxY - topY : c.frame.minY - f.minY
            Check.ok("\(name), \(s.id): угол \(c.corner) на месте", abs(x) < 0.01 && abs(y) < 0.01)
        }
    }
}

// MARK: что пересобирать

private func planChecks() {
    typealias D = DisplayPlan.Diff
    let a = macbook, b = Fake.display("B", x: 1728, y: 37, 1920, 1080), c = Fake.display("C", x: 3648, y: 0, 2560, 1440)
    func diff(_ old: [DisplaySlot], _ new: [DisplaySlot]) -> D { DisplayPlan.diff(old: old, new: new) }
    let two = slots([a, b])
    Check.equal("ничего не изменилось", diff(two, slots([a, b])), D(keep: ["A", "B"]))
    Check.equal("подключили третий", diff(two, slots([a, b, c])), D(keep: ["A", "B"], add: ["C"]))
    Check.equal("отключили второй", diff(two, slots([a])), D(keep: ["A"], remove: ["B"]))
    Check.equal("другой порядок в списке", diff(two, slots([b, a])), D(keep: ["B", "A"]))
    Check.equal("первый запуск", diff([], two), D(add: ["A", "B"]))
    Check.equal("экраны пропали", diff(two, []), D(remove: ["A", "B"]))

    func changed(_ f: (inout DisplayInfo) -> Void) -> D { var n = b; f(&n); return diff(two, slots([a, n])) }
    let same = D(keep: ["A", "B"]), again = D(keep: ["A"], rebuild: ["B"])
    Check.equal("частота, имя и номер на вид не влияют", changed { $0.refresh = 144; $0.name = "x"; $0.displayID = 77 }, same)
    Check.equal("сменился масштаб", changed { $0.scale = 1 }, again)
    Check.equal("сменилось разрешение", changed { $0.frame.size.width = 1600; $0.visibleFrame.size.width = 1600 }, again)
    Check.equal("экран подвинули", changed { $0.frame.origin.y -= 100; $0.visibleFrame.origin.y -= 100 }, again)
    Check.equal("повернули", changed { $0.frame.size = CGSize(width: 1080, height: 1920); $0.visibleFrame.size = CGSize(width: 1080, height: 1895) }, again)
    Check.equal("сменился профиль цвета", changed { $0.colorSpace = CGColorSpace(name: CGColorSpace.displayP3) }, again)
    Check.equal("строка меню стала скрываться", changed { $0.visibleFrame.size.height = 1080 }, again)
    Check.equal("скрытый Dock оставил 4 pt", changed { $0.visibleFrame.origin.y += 4; $0.visibleFrame.size.height -= 4 }, same)
    Check.equal("Dock переехал на второй", changed { $0.visibleFrame.origin.y += 70; $0.visibleFrame.size.height -= 70 }, again)

    let docked = Fake.display("B", x: 1728, y: 37, 2560, 1440, dock: 70)
    let wide = DockContents(tile: 48, icons: 13, separators: 2), usual = DockContents(tile: 48, icons: 12, separators: 2)
    Check.equal("Dock стал шире: пересобран только его экран", diff(slots([a, docked], dock: usual), slots([a, docked], dock: wide)), again)
    Check.equal("Dock стал шире, снизу гирлянды нет", diff(slots([a, docked], edges: .topSides, dock: usual), slots([a, docked], edges: .topSides, dock: wide)), same)

    // смена главного: начало координат переезжает, рамки обоих экранов другие
    var a2 = a, b2 = b
    for i in [0, 1] { let d = i == 0 ? a : b; var n = d; n.frame.origin.x -= 1728; n.frame.origin.y -= 37; n.visibleFrame.origin.x -= 1728; n.visibleFrame.origin.y -= 37; n.isMain = i == 1; if i == 0 { a2 = n } else { b2 = n } }
    Check.equal("сменился главный", diff(two, slots([b2, a2])), D(rebuild: ["B", "A"]))

    var alone = b; alone.isMain = true
    Check.equal("крышку закрыли, внешний стал главным и не тронут", diff(two, slots([alone])), D(keep: ["B"], remove: ["A"]))
    Check.equal("сменилась модель: пересобраны все", DisplayPlan.diff(old: two, new: two, contentChanged: true), D(rebuild: ["A", "B"]))
}

private func burstChecks() {
    var b = EventBurst()
    Check.ok("одно событие: 0,3 с тишины", abs(b.delay(at: 100) - 0.3) < 1e-9)
    Check.ok("второе через 0,2 с: снова 0,3", abs(b.delay(at: 100.2) - 0.3) < 1e-9)
    Check.ok("поток событий: не позже 1,5 с от первого", abs(b.delay(at: 101.4) - 0.1) < 1e-9 && b.delay(at: 102) == 0)
    b.reset()
    Check.ok("после пересборки отсчет заново", abs(b.delay(at: 200) - 0.3) < 1e-9)
}

// MARK: контроллер с настоящими окнами, которые не показываются (гирлянда выключена, показ подменен счетчиком)

/// Рамки совпали с точностью до целых пикселей.
private func near(_ a: CGRect, _ b: CGRect) -> Bool {
    let d: [CGFloat] = [a.minX - b.minX, a.minY - b.minY, a.width - b.width, a.height - b.height]
    return d.allSatisfy { abs($0) <= 1 }
}

/// Контроллер на искусственных экранах.
@MainActor private final class Stand {
    let settings = Settings()
    let g: GarlandController
    var now: [DisplayInfo], shown: [String] = []

    init(_ all: [DisplayInfo]) {
        now = all
        settings.enabled = false; settings.hiddenUntil = nil; settings.previewModel = nil; settings.previewMode = nil; settings.calmUntil = nil
        settings.model = "spruce"; settings.edges = .all; settings.thickness = .thin; settings.backdrop = .dark
        settings.mode = .chase; settings.speed = .normal; settings.brightness = 0.85; settings.sign = .none; settings.notchLights = false
        g = GarlandController(settings: settings)
        g.readDisplays = { [unowned self] in now }
        g.readDock = { DockContents(tile: 48, icons: 5, separators: 1) }
        g.fingerprint = { [] }
        g.present = { [unowned self] in shown.append($0.display.id) }
    }
    var ids: [String] { g.screens.map(\.display.id) }
    var panels: [GarlandPanel] { g.screens.flatMap(\.panels) }
    func wait(_ s: TimeInterval) { waitDelivered(s) }
    func connect(_ list: [DisplayInfo]) { now = list; g.screensChanged(); wait(0.5) }
    func close() { now = []; g.rebuild() }

    /// На экранах ровно те окна, что в раскладке: ничего лишнего и ничего не видно.
    func clean(_ name: String) {
        Check.equal("\(name): окон столько, сколько в раскладке", panels.count, g.slots.reduce(0) { $0 + $1.layout.strips.count + $1.layout.corners.count })
        for (s, slot) in zip(g.screens, g.slots) {
            let want = slot.layout.strips.map(\.frame) + slot.layout.corners.map(\.frame)
            Check.ok("\(name), \(s.display.id): окна по раскладке", s.display.id == slot.id && zip(s.panels, want).allSatisfy { near($0.frame, $1) })
        }
        hidden(name)
    }
    func hidden(_ name: String) { Check.ok("\(name): на экран ничего не вышло", !panels.contains(where: \.isVisible)) }
}

@MainActor private func controllerChecks() {
    let a = Fake.display("A", 1000, 640, scale: 1, main: true), b = Fake.display("B", x: 1000, y: -60, 900, 600, scale: 1)
    let c = Fake.display("C", x: -800, y: 20, 800, 600, scale: 1)
    let t = Stand([a, b]), g = t.g

    g.rebuild()
    Check.equal("старт: два экрана", t.ids, ["A", "B"]); t.clean("старт")
    let a1 = g.screens[0]; var b1: ScreenGarland? = g.screens[1]
    g.rebuild()
    Check.ok("повтор без изменений: окна те же", g.screens[0] === a1 && g.screens[1] === b1)
    g.rebuildIfDockChanged()
    Check.ok("запуск программы без изменений Dock: окна те же", g.screens[0] === a1 && g.screens[1] === b1)

    // пачка событий: подключение третьего
    // Пересборка законна после 0,3 с тишины или через 1,5 с от начала пачки. Машина может замереть и сама создать такую паузу,
    // поэтому паузы измеряем, а пачку у порога повторяем. Пересборка без паузы по-прежнему ошибка.
    var calm = false
    for _ in 0..<20 where !calm {
        t.connect([a, b])
        t.now = [a, b, c]
        let clock = { ProcessInfo.processInfo.systemUptime }, start = clock()
        var longest = 0.0
        for _ in 0..<8 {
            let sent = clock()
            g.screensChanged(); t.wait(0.02)
            longest = max(longest, clock() - sent)
        }
        calm = longest < 0.2 && clock() - start < 1.2
    }
    Check.ok("пачка событий прошла без пауз у порога", calm)
    Check.equal("пачка еще идет, пересборки не было", t.ids, ["A", "B"])
    t.wait(0.6)
    Check.equal("новый монитор получил гирлянду сам", t.ids, ["A", "B", "C"]); t.clean("третий")
    Check.ok("соседние экраны не тронуты", g.screens[0] === a1 && g.screens[1] === b1)
    Check.equal("список экранов у контроллера", g.displays, [a, b, c])

    // отключение: окна уходят сразу, не дожидаясь тишины
    let leaving = { [weak b1] in b1 }
    b1 = nil
    t.now = [a, c]
    g.screensChanged()
    Check.equal("окна отключенного монитора убраны сразу", t.ids, ["A", "C"]); t.clean("отключение")
    // дребезг кабеля: вернулся, пропал и вернулся за доли секунды
    for list in [[a, b, c], [a, c], [a, b, c]] { t.now = list; g.screensChanged(); t.wait(0.05) }
    t.wait(0.6)
    Check.equal("дребезг: экраны без повторов", t.ids, ["A", "B", "C"]); t.clean("дребезг")
    Check.ok("дребезг: главный не тронут", g.screens[0] === a1)
    Check.ok("окна отключенного монитора освобождены из памяти", leaving() == nil)

    // подключают второй такой же монитор: на миг у обоих одни координаты, и первый выпадает из списка, хотя он на месте
    let kept = t.ids.compactMap { id in g.screens.first { $0.display.id == id } }
    g.isConnected = { _ in true }
    t.now = [b, c]; g.screensChanged()
    Check.equal("живой монитор на миг выпал из списка: окна на месте", t.ids, ["A", "B", "C"])
    t.now = [a, b, c]; g.screensChanged(); t.wait(0.6)
    Check.ok("живой монитор вернулся в список: окна те же", g.screens.count == 3 && zip(g.screens, kept).allSatisfy { $0 === $1 })
    Check.ok("номер отключенного монитора не считается живым", [0, 77, 99999, 4_000_000_000].allSatisfy { !GarlandController.isOnline($0) })
    Check.ok("главный экран этого Mac живой", GarlandController.isOnline(CGMainDisplayID()))
    // не вернулся: пересборка в конце пачки все равно его убирает
    t.connect([b, c])
    Check.equal("монитора в списке так и нет: окна убраны", t.ids, ["B", "C"])
    g.isConnected = { GarlandController.isOnline($0) }
    t.connect([a, b, c])

    // значок самого Glowrim: временный гирлянду не сдвигает, постоянный сдвигает без событий macOS
    let own = "com.glowrim.app", others = ["com.apple.finder", "a.pinned", "b.open"]
    func extra(_ run: [String], _ stays: Bool) -> Set<String> { DockContents.extraIcons(running: run, pinned: ["a.pinned"], own: own, ownStays: stays) }
    Check.equal("значок на время запуска в длину Dock не входит", extra(others + [own], false), extra(others, false))
    Check.equal("постоянный значок входит, даже если еще не появился", extra(others, true), ["b.open", own])
    Check.equal("закрепленный Glowrim не считается дважды", DockContents.extraIcons(running: [own], pinned: [own], own: own, ownStays: true), [])
    let stays = DockContents.ownIconStays, dock = g.readDock
    DockContents.ownIconStays = false
    g.readDock = { DockContents(tile: 48, icons: DockContents.ownIconStays ? 6 : 5, separators: 1) }
    t.connect([Fake.display("D", 1000, 640, scale: 1, main: true, dock: 70)])
    let short = g.slots.map(\.dock.length), still = g.screens.first
    g.ownDockIcon(stays: false); t.wait(1.3)
    Check.ok("значок только на время: окна те же", g.screens.first === still && (short.first ?? 0) > 0)
    g.ownDockIcon(stays: true); t.wait(1.3)
    Check.ok("постоянный значок включили: место под Dock стало шире само", (g.slots.first?.dock.length ?? 0) > (short.first ?? 0))
    g.ownDockIcon(stays: false); t.wait(1.3)
    Check.equal("значок убрали: место под Dock прежнее", g.slots.map(\.dock.length), short)
    DockContents.ownIconStays = stays; g.readDock = dock
    t.connect([a, b, c])

    // все экраны пропали на время переключения
    t.connect([])
    Check.ok("экранов нет, окон тоже", g.screens.isEmpty && g.slots.isEmpty)
    t.connect([a, b])
    Check.equal("экраны вернулись", t.ids, ["A", "B"]); t.clean("возврат")

    // настройку сменили, пока монитор был отключен: он возвращается уже с новой
    t.connect([a])
    t.settings.edges = .topSides; t.wait(0.1)
    t.connect([a, b])
    Check.equal("вернувшийся монитор взял новые края", g.screens.map { $0.layout.strips.count }, [3, 3]); t.clean("новые края")

    // пересборка не показывает гирлянду там, где она спрятана (фильм на втором экране)
    t.shown = []
    g.screens[0].suppressed = false; g.screens[1].suppressed = true
    g.screens[0].slideTop(up: true, animated: false)
    t.settings.thickness = .medium; g.rebuild()
    Check.equal("смена размера: сразу показан только видимый экран", t.shown, ["A"])
    Check.equal("смена размера: верх остался под строкой меню", g.screens.map(\.topUp), [true, false])
    t.hidden("смена размера")
    t.close()
}

/// Каждая настройка меняется один раз и видна на всех мониторах.
@MainActor private func sharedSettingsChecks() {
    var a = Fake.display("A", 1000, 640, scale: 1, main: true, safeTop: 32)
    a.notchLeft = rect(0, 608, 420, 32); a.notchRight = rect(580, 608, 420, 32)
    let b = Fake.display("B", x: 1000, y: -60, 900, 600, scale: 1), c = Fake.display("C", x: -600, y: 20, 600, 800, scale: 2)
    let light = LightDriver.shared, clock = light.now, paused = light.paused
    var time = CACurrentMediaTime()
    light.now = { time }
    defer { light.now = clock; light.paused = paused }

    for all in [[a, b], [a, b, c]] {
        let t = Stand(all), g = t.g, s = t.settings, n = all.count, name = "экранов \(n)"
        g.rebuild()
        /// Сменить настройку и убедиться, что пересобраны все экраны.
        func rebuilt(_ what: String, _ change: () -> Void) {
            let old = g.screens
            change(); t.wait(0.05)
            Check.equal("\(name), \(what): экраны на месте", t.ids, all.map(\.id))
            Check.ok("\(name), \(what): обновились все", zip(old, g.screens).allSatisfy { $0 !== $1 })
            t.hidden("\(name), \(what)")
        }
        /// Есть ли на экране огни с такими номерами семей: 900 000–900 007 у надписи, с 800 000 у выреза.
        func lamps(_ of: ClosedRange<Int>) -> [Bool] { g.screens.map { $0.units.contains { of.contains($0.family) } } }
        let sign = 900_000...900_007, notch = 800_000...800_020
        let everywhere = [Bool](repeating: true, count: n), nowhere = [Bool](repeating: false, count: n)

        rebuilt("модель") { s.model = "cedar" }
        rebuilt("толщина") { s.thickness = .lush }
        Check.equal("\(name): толщина у каждого от короткой стороны", g.screens.map(\.layout.thickness),
                    all.map { (min($0.frame.width, $0.frame.height) * Thickness.lush.fraction).rounded() })
        rebuilt("фон") { s.backdrop = .light }

        Check.equal("\(name): без надписи", lamps(sign), nowhere)
        for style in n == 2 ? [.wire] : SignStyle.allCases where style != .none {
            rebuilt("надпись \(style)") { s.sign = style }
            Check.equal("\(name): надпись \(style) на каждом мониторе", lamps(sign), everywhere)
            for scr in g.screens {
                let base = scr.layout.strips.map(\.frame) + scr.layout.corners.map(\.frame)
                let extra = scr.panels.filter { p in !base.contains { near($0, p.frame) } }
                Check.ok("\(name), \(scr.display.id): надпись \(style) одна, по центру и внутри экрана",
                         extra.count == 1 && abs(extra[0].frame.midX - scr.display.frame.midX) <= 1 && scr.display.frame.contains(extra[0].frame))
            }
        }
        rebuilt("края без верха") { s.edges = .sidesBottom }
        Check.equal("\(name): без верхнего края надписи нет нигде", lamps(sign), nowhere)
        Check.equal("\(name): края одни", g.screens.map { $0.layout.strips.map(\.side) }, all.map { _ in [.right, .left, .bottom] })
        rebuilt("края с верхом") { s.edges = .topSides }
        Check.equal("\(name): верх вернулся, надпись тоже", lamps(sign), everywhere)
        rebuilt("огни выреза") { s.notchLights = true }
        Check.equal("\(name): огни выреза только у экрана с вырезом", lamps(notch), all.map(\.hasNotch))

        let same = g.screens
        s.brightness = 0.4; t.wait(0.05)
        Check.ok("\(name): яркость на всех", g.screens.allSatisfy { ($0.lightHolders + $0.glowHolders).allSatisfy { abs($0.opacity - 0.4) < 0.001 } })

        /// Яркость огней каждого экрана в момент time.
        func look(after dt: TimeInterval) -> [[Float]] {
            time += dt
            light.paused = false
            g.screens.forEach { light.show(key: $0) }
            light.tick()
            return g.screens.map { $0.units.map(\.ember.opacity) }
        }
        func moved(_ x: [[Float]], _ y: [[Float]]) -> [Bool] { zip(x, y).map { p, q in zip(p, q).contains { abs($0 - $1) > 0.05 } } }
        if !g.reduceMotion {       // с «Уменьшить движение» огни неподвижны в любом режиме
            for speed in Speed.allCases {
                s.speed = speed; t.wait(0.05)
                let period = 9.375 * speed.factor
                _ = look(after: 5)
                let start = look(after: 0), half = look(after: period / 2), full = look(after: period / 2)
                Check.equal("\(name), скорость \(speed): огонь бежит на всех", moved(start, half), everywhere)
                Check.equal("\(name), скорость \(speed): круг у всех за одно время", moved(start, full), nowhere)
            }
        }
        s.mode = .steady; t.wait(0.05)
        // в ровном свете лампа не опускается ниже 0,8, в бегущем огне между кометами около 0,4
        let floor = look(after: 5).map { $0.min() ?? 0 }
        Check.ok("\(name): ровный свет на всех: \(floor)", floor.allSatisfy { $0 > 0.8 })
        Check.ok("\(name): режим, скорость и яркость окон не пересобирали", zip(same, g.screens).allSatisfy { $0 === $1 })
        t.hidden(name)

        // выключатель один: видимость решается сразу для всего списка
        var input = VisibilityInput(displays: g.displays, enabled: true, hiddenUntil: nil, autoHideFullScreen: true, callInFront: false,
                                    displaysAsleep: false, sessionAway: false, topEdge: true, watchesTyping: false)
        Check.equal("\(name): включено на всех", Visibility.decide(input).visible, Set(all.map(\.id)))
        input.enabled = false
        Check.ok("\(name): выключено на всех", Visibility.decide(input).visible.isEmpty)
        t.close()
    }
}

/// Выбор экранов, сохраненный прежней версией, после обновления не действует.
@MainActor private func oldChoiceChecks() {
    guard Bundle.main.bundleIdentifier?.hasPrefix("com.glowrim.selfcheck.") == true else { return Check.ok("старый выбор: настройки проверок отдельные", false) }
    let a = Fake.display("A", 1000, 640, scale: 1, main: true), b = Fake.display("B", x: 1000, y: -60, 900, 600, scale: 1)
    let d = UserDefaults.standard
    for (name, mode, off) in [("только главный", 1, []), ("выбранные, второй выключен", 2, ["B"]), ("выключены все", 2, ["A", "B"])] as [(String, Int, [String])] {
        d.set(mode, forKey: "displayMode"); d.set(off, forKey: "displaysOff")
        let t = Stand([a, b])
        t.g.rebuild()
        Check.equal("после обновления, раньше «\(name)»: горят все", t.ids, ["A", "B"])
        t.close()
    }
    d.removeObject(forKey: "displayMode"); d.removeObject(forKey: "displaysOff")
}
