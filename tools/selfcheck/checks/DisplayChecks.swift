import AppKit

// Экраны здесь искусственные: проверяется расчет, а не поведение macOS с настоящими мониторами. Окна не показываются.

@MainActor func displayChecks() {
    Check.group("Экраны")
    selectionChecks()
    identityChecks()
    dockSideChecks()
    frameTableChecks()
    planChecks()
    burstChecks()
    controllerChecks()
}

/// Размеры деталей, близкие к настоящим.
private let metrics = ModelMetrics(hOut: 270, arm: 500, overlap: 149, corner: 560)
private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
private let macbook = Fake.display("A", 1728, 1117, main: true, safeTop: 32)

private func slots(_ all: [DisplayInfo], mode: DisplayMode = .all, off: Set<String> = [], sign: Bool = false, edges: Edges = .all,
                   dock: DockContents = DockContents(tile: 48, icons: 12, separators: 2)) -> [DisplaySlot] {
    DisplayPlan.slots(all: all, mode: mode, off: off, usesSign: sign, metrics: metrics, edges: edges, thickness: .medium,
                      dock: { DockInfo.make(display: $0, contents: dock) })
}

// MARK: выбор и имена

private func selectionChecks() {
    let a = macbook, b = Fake.display("B", x: -1920, y: 40, 1920, 1080, scale: 1), c = Fake.display("C", x: 1728, y: 0, 2560, 1440)
    Check.equal("все", DisplaySelection.active([a, b], mode: .all, off: ["A"]).map(\.id), ["A", "B"])
    Check.equal("только главный", DisplaySelection.active([a, b], mode: .main, off: ["A"]).map(\.id), ["A"])
    Check.equal("выбранные", DisplaySelection.active([a, b], mode: .chosen, off: ["A", "нет такого"]).map(\.id), ["B"])
    Check.equal("надпись на экране с вырезом", DisplaySelection.signHost([b, a])?.id, "A")
    Check.equal("крышка закрыта, надпись на главном", DisplaySelection.signHost([c, b].map { var d = $0; d.isMain = d.id == "B"; return d })?.id, "B")

    // отключили и подключили обратно: выбор на месте
    let off: Set<String> = ["B"]
    Check.equal("монитор отключен", DisplaySelection.active([a], mode: .chosen, off: off).map(\.id), ["A"])
    Check.equal("подключен обратно, остается выключенным", DisplaySelection.active([a, b], mode: .chosen, off: off).map(\.id), ["A"])
    Check.equal("незнакомый монитор горит", DisplaySelection.active([a, b, c], mode: .chosen, off: off).map(\.id), ["A", "C"])

    let one = DisplaySelection.set("B", on: false, all: [a, b, c], mode: .all, off: [])
    Check.ok("из «все» выключили один", one.mode == .chosen && one.off == ["B"])
    let two = DisplaySelection.set("B", on: true, all: [a, b, c], mode: .main, off: [])
    Check.ok("из «только главный» включили второй", two.mode == .chosen && two.off == ["C"])
    let far = DisplaySelection.set("A", on: false, all: [a, b], mode: .chosen, off: ["далеко"])
    Check.ok("выбор отключенного монитора не теряется", far.off == ["A", "далеко"])

    var l = Fake.display("L", x: -2560, 2560, 1440), r = Fake.display("R", x: 1728, 2560, 1440), u = Fake.display("U", x: 1728, y: 1440, 2560, 1440)
    l.name = "LG"; r.name = "LG"; u.name = "LG"
    Check.equal("одинаковые мониторы: слева направо, сверху вниз", DisplaySelection.titles([r, a, u, l]),
                ["A": "A", "L": "LG (1)", "U": "LG (2)", "R": "LG (3)"])
    var nameless = b; nameless.name = " "
    Check.equal("монитор без имени", DisplaySelection.titles([nameless])["B"], "Экран")

    let names = DisplaySelection.remember(["B": "Dell"], connected: [a], off: ["B"], limit: 1)
    Check.equal("выключенный монитор помним сверх предела", names, ["A": "A", "B": "Dell"])
    Check.equal("забываем лишний", DisplaySelection.remember(["X": "старый"], connected: [a], off: [], limit: 1), ["A": "A"])
    Check.equal("отключенные выключенные", DisplaySelection.offline(names, connected: [a], off: ["B", "A"]).map(\.title), ["Dell"])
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
    let table: [(String, [DisplayInfo], DisplayMode, Set<String>, [Want])] = [
        ("один MacBook с вырезом", [a], .all, [], [wantA]),
        ("внешний справа, масштаб 1", [a, right], .all, [], [wantA, wantRight]),
        ("тот же внешний, масштаб 2", [a, { var d = right; d.scale = 2; d.refresh = 144; return d }()], .all, [], [wantA, wantRight]),
        ("внешний слева, x отрицательный", [a, Fake.display("B", x: -1920, y: 40, 1920, 1080)], .all, [], [wantA,
            Want(id: "B", top: rect(-1920, 956, 1920, 139), right: rect(-143, 40, 143, 1055), bottom: rect(-1920, 40, 1920, 137), left: rect(-1920, 40, 143, 1055))]),
        ("внешний сверху", [a, Fake.display("B", x: -96, y: 1117, 1920, 1080)], .all, [], [wantA,
            Want(id: "B", top: rect(-96, 2033, 1920, 139), right: rect(1681, 1117, 143, 1055), bottom: rect(-96, 1117, 1920, 137), left: rect(-96, 1117, 143, 1055))]),
        ("внешний снизу, y отрицательный", [a, Fake.display("B", x: -400, y: -1440, 2560, 1440)], .all, [], [wantA,
            Want(id: "B", top: rect(-400, -195, 2560, 170), right: rect(1984, -1440, 176, 1415), bottom: rect(-400, -1440, 2560, 167), left: rect(-400, -1440, 176, 1415))]),
        ("главный 4K, MacBook справа ниже", [Fake.display("B", 3840, 2160, scale: 1, main: true), { var d = Fake.display("A", x: 3840, y: -300, 1728, 1117, safeTop: 32); d.isMain = false; return d }()], .all, [], [
            Want(id: "B", top: rect(0, 1902, 3840, 233), right: rect(3599, 0, 241, 2135), bottom: rect(0, 0, 3840, 228), left: rect(0, 0, 241, 2135)),
            Want(id: "A", top: rect(3840, 643, 1728, 142), right: rect(5422, -300, 146, 1085), bottom: rect(3840, -300, 1728, 139), left: rect(3840, -300, 146, 1085))]),
        ("крышка закрыта, остался внешний", [Fake.display("B", 2560, 1440, main: true)], .all, [], [
            Want(id: "B", top: rect(0, 1245, 2560, 170), right: rect(2384, 0, 176, 1415), bottom: rect(0, 0, 2560, 167), left: rect(0, 0, 176, 1415))]),
        ("экран размером с iPad (Sidecar)", [a, Fake.display("S", x: 1728, y: 93, 1366, 1024)], .chosen, ["A"], [
            Want(id: "S", top: rect(1728, 959, 1366, 133), right: rect(2957, 93, 137, 999), bottom: rect(1728, 93, 1366, 131), left: rect(1728, 93, 137, 999))]),
        ("на втором экране нет строки меню", [a, Fake.display("B", x: 1728, y: 37, 1920, 1080, menu: 0)], .chosen, ["A"], [
            Want(id: "B", top: rect(1728, 978, 1920, 139), right: rect(3505, 37, 143, 1080), bottom: rect(1728, 37, 1920, 137), left: rect(1728, 37, 143, 1080))]),
        ("сменилось разрешение: 1920×1080", [Fake.display("B", 1920, 1080, main: true)], .all, [], [
            Want(id: "B", top: rect(0, 916, 1920, 139), right: rect(1777, 0, 143, 1055), bottom: rect(0, 0, 1920, 137), left: rect(0, 0, 143, 1055))]),
        ("видеоповтор: два экрана с одной картинкой", DisplayInfo.normalized([a, twin]), .all, [], [wantA]),
        ("только главный", [a, right], .main, [], [wantA]),
        ("MacBook выключен", [a, right], .chosen, ["A"], [wantRight]),
        ("выключены все", [a, right], .chosen, ["A", "B"], []),
        ("экранов нет", [], .all, [], []),
    ]
    for (name, all, mode, off, want) in table {
        let got = slots(all, mode: mode, off: off)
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
    Check.equal("сменился главный, горят все", diff(two, slots([b2, a2])), D(rebuild: ["B", "A"]))
    Check.equal("сменился главный, горит только он", diff(slots([a, b], mode: .main), slots([b2, a2], mode: .main)), D(add: ["B"], remove: ["A"]))

    Check.equal("выключили один экран, второй не тронут", diff(two, slots([a, b], mode: .chosen, off: ["B"])), D(keep: ["A"], remove: ["B"]))
    let lid = slots([a, b], sign: true)
    Check.equal("надпись на экране с вырезом", lid.map(\.hostsSign), [true, false])
    var alone = b; alone.isMain = true
    Check.equal("крышку закрыли, надпись перешла на внешний", diff(lid, slots([alone], sign: true)), D(rebuild: ["B"], remove: ["A"]))
    Check.equal("экран с вырезом выключен, надпись на оставшемся", slots([a, b], mode: .chosen, off: ["A"], sign: true).map(\.hostsSign), [true])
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

@MainActor private func controllerChecks() {
    let settings = Settings()
    settings.enabled = false; settings.hiddenUntil = nil; settings.previewModel = nil
    settings.model = "spruce"; settings.edges = .all; settings.thickness = .thin; settings.backdrop = .dark
    settings.sign = .none; settings.notchLights = false
    settings.displayMode = .all; settings.displaysOff = []
    let g = GarlandController(settings: settings)
    let a = Fake.display("A", 1000, 640, scale: 1, main: true), b = Fake.display("B", x: 1000, y: -60, 900, 600, scale: 1)
    let c = Fake.display("C", x: -800, y: 20, 800, 600, scale: 1)
    var now = [a, b], shown: [String] = [], lists: [[String]] = []
    g.readDisplays = { now }
    g.readDock = { DockContents(tile: 48, icons: 5, separators: 1) }
    g.fingerprint = { [] }
    g.present = { shown.append($0.display.id) }
    g.onDisplaysChange = { lists.append($0.map(\.id)) }
    func ids() -> [String] { g.screens.map(\.display.id) }
    func wait(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func panels() -> [GarlandPanel] { g.screens.flatMap(\.panels) }
    /// На экранах ровно те окна, что в раскладке: ничего лишнего и ничего не видно.
    func clean(_ name: String) {
        Check.equal("\(name): окон столько, сколько в раскладке", panels().count, g.slots.reduce(0) { $0 + $1.layout.strips.count + $1.layout.corners.count })
        for (s, slot) in zip(g.screens, g.slots) {
            let want = slot.layout.strips.map(\.frame) + slot.layout.corners.map(\.frame)
            let near = zip(s.panels.map(\.frame), want).allSatisfy { p, w in
                abs(p.minX - w.minX) <= 1 && abs(p.minY - w.minY) <= 1 && abs(p.width - w.width) <= 1 && abs(p.height - w.height) <= 1 }
            Check.ok("\(name), \(s.display.id): окна по раскладке", s.display.id == slot.id && near)
        }
        Check.ok("\(name): на экран ничего не вышло", !panels().contains(where: \.isVisible))
    }

    g.rebuild()
    Check.equal("старт: два экрана", ids(), ["A", "B"]); clean("старт")
    let a1 = g.screens[0]; var b1: ScreenGarland? = g.screens[1]
    g.rebuild()
    Check.ok("повтор без изменений: окна те же", g.screens[0] === a1 && g.screens[1] === b1)
    g.rebuildIfDockChanged()
    Check.ok("запуск программы без изменений Dock: окна те же", g.screens[0] === a1 && g.screens[1] === b1)

    // пачка событий: подключение третьего
    now = [a, b, c]
    for _ in 0..<8 { g.screensChanged(); wait(0.02) }
    Check.equal("пачка еще идет, пересборки не было", ids(), ["A", "B"])
    wait(0.6)
    Check.equal("третий экран добавлен один раз", ids(), ["A", "B", "C"]); clean("третий")
    Check.ok("соседние экраны не тронуты", g.screens[0] === a1 && g.screens[1] === b1)
    Check.equal("список экранов сообщен по разу на изменение", lists, [["A", "B"], ["A", "B", "C"]])

    // отключение: окна уходят сразу, не дожидаясь тишины
    let leaving = { [weak b1] in b1 }
    b1 = nil
    now = [a, c]
    g.screensChanged()
    Check.equal("окна отключенного монитора убраны сразу", ids(), ["A", "C"]); clean("отключение")
    // дребезг кабеля: вернулся, пропал и вернулся за доли секунды
    for list in [[a, b, c], [a, c], [a, b, c]] { now = list; g.screensChanged(); wait(0.05) }
    wait(0.6)
    Check.equal("дребезг: экраны без повторов", ids(), ["A", "B", "C"]); clean("дребезг")
    Check.ok("дребезг: главный не тронут", g.screens[0] === a1)
    Check.ok("окна отключенного монитора освобождены из памяти", leaving() == nil)

    // все экраны пропали на время переключения
    now = []; g.screensChanged(); wait(0.5)
    Check.ok("экранов нет, окон тоже", g.screens.isEmpty && g.slots.isEmpty)
    now = [a, b]; g.screensChanged(); wait(0.5)
    Check.equal("экраны вернулись", ids(), ["A", "B"]); clean("возврат")

    // выбор экранов
    let a2 = g.screens[0]
    settings.displayMode = .chosen; settings.displaysOff = ["B"]; wait(0.1)
    Check.equal("второй выключен", ids(), ["A"])
    Check.ok("первый не пересобирался", g.screens.first === a2)
    now = [a]; g.screensChanged(); wait(0.5); now = [a, b]; g.screensChanged(); wait(0.5)
    Check.equal("второй отключили и подключили: остается выключенным", ids(), ["A"])
    settings.displaysOff = []; wait(0.1)
    Check.equal("второй включен", ids(), ["A", "B"])
    Check.ok("первый так и не пересобирался", g.screens.first === a2)
    settings.displayMode = .main; wait(0.1)
    Check.equal("только главный", ids(), ["A"]); clean("только главный")

    // пересборка не показывает гирлянду там, где она спрятана (фильм на втором экране)
    settings.displayMode = .all; wait(0.1)
    shown = []
    g.screens[0].suppressed = false; g.screens[1].suppressed = true
    settings.thickness = .medium; g.rebuild()
    Check.equal("смена размера: сразу показан только видимый экран", shown, ["A"])
    clean("смена размера")
    now = []; g.rebuild()
}
