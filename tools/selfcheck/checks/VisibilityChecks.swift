import AppKit

@MainActor func visibilityChecks() {
    Check.group("Видимость")
    decisionChecks()
    coverageChecks()
    toppedOutChecks()
    visibilityWatchChecks()
}

// MARK: решение: таблица случаев

private func decisionChecks() {
    let now = Date(timeIntervalSince1970: 1_000_000), hour = now.addingTimeInterval(3600)
    let a = Fake.display("A", 1728, 1117, main: true, safeTop: 32), b = Fake.display("B", x: 1728, 1920, 1080), c = Fake.display("C", x: -1080, 1080, 1920)
    let all: Set<String> = ["A", "B", "C"]
    func row(_ name: String, _ visible: Set<String>, _ reason: VisibilityDecision.Reason? = nil, poll: Bool, click: Bool = false,
             _ set: (inout VisibilityInput) -> Void) {
        var i = VisibilityInput(displays: [a, b, c], now: now)
        i.watchesTyping = true
        set(&i)
        let d = Visibility.decide(i)
        Check.equal("\(name): экраны", d.visible, visible)
        Check.equal("\(name): причина", d.reason, reason)
        Check.equal("\(name): опрос окон", d.pollWindows, poll)
        Check.equal("\(name): проверка после щелчка", d.recheckOnClick, click)
        Check.equal("\(name): огни и печать только у видимой", [d.animate, d.pollTyping], [!visible.isEmpty, !visible.isEmpty])
    }
    row("обычный стол", all, poll: true) { _ in }
    row("полный экран на одном", ["A", "C"], poll: true) { $0.native = ["B"] }
    row("полный экран на двух", ["B"], poll: true) { $0.native = ["A", "C"] }
    row("полный экран везде", [], .fullScreen, poll: false) { $0.native = all }
    row("игра без рамки на одном", ["B", "C"], poll: true) { $0.borderless = ["A"] }
    row("полный экран и игра везде", [], .fullScreen, poll: false, click: true) { $0.native = ["B", "C"]; $0.borderless = ["A"] }
    row("автоскрытие выключено", all, poll: true) { $0.native = all; $0.autoHideFullScreen = false }
    row("полный экран на мониторе без гирлянды", ["A"], poll: true) { $0.displays = [a]; $0.native = ["B"] }
    row("гирлянда на одном мониторе, он занят", [], .fullScreen, poll: false) { $0.displays = [b]; $0.native = ["B"] }
    row("выключатель", [], .off, poll: false) { $0.enabled = false }
    row("выключатель важнее паузы", [], .off, poll: false) { $0.enabled = false; $0.hiddenUntil = hour; $0.native = all }
    row("пауза на час", [], .until(hour), poll: false) { $0.hiddenUntil = hour }
    row("пауза закончилась ровно сейчас", all, poll: true) { $0.hiddenUntil = now }
    row("пауза кончилась во время фильма", ["A", "C"], poll: true) { $0.hiddenUntil = now; $0.native = ["B"] }
    row("звонок впереди", [], .call, poll: false) { $0.callInFront = true }
    row("сон экрана", [], .away, poll: false) { $0.displaysAsleep = true }
    row("блокировка или другой пользователь", [], .away, poll: false) { $0.sessionAway = true }
    row("сон при выключенной гирлянде", [], .away, poll: false) { $0.displaysAsleep = true; $0.enabled = false }
    row("ни одного экрана", [], poll: false) { $0.displays = [] }
    row("без верха и без автоскрытия опрашивать нечего", all, poll: false) { $0.autoHideFullScreen = false; $0.topEdge = false }

    typealias C = Visibility.Covered
    Check.equal("опрос не снимает полный экран: строка меню выехала под указателем",
                Visibility.merge(old: C(native: ["A"]), new: C(), trigger: .poll), C(native: ["A"]))
    Check.equal("событие снимает полный экран", Visibility.merge(old: C(native: ["A"]), new: C(), trigger: .event), C())
    Check.equal("опрос снимает окно без рамки", Visibility.merge(old: C(borderless: ["A"]), new: C(), trigger: .poll), C())
    Check.equal("опрос находит новое", Visibility.merge(old: C(native: ["A"]), new: C(borderless: ["B"]), trigger: .poll), C(native: ["A"], borderless: ["B"]))
}

// MARK: полный экран на числах

private typealias W = FullScreen.Window
private let app: pid_t = 10, other: pid_t = 11, overlay: pid_t = 12, own: pid_t = 99
private func win(_ pid: pid_t, _ f: CGRect, layer: Int = 0) -> W { W(pid: pid, frame: f, layer: layer) }
private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
private func bar(_ f: CGRect, _ h: CGFloat = 24) -> W { W(pid: 1, frame: rect(f.minX, f.maxY - h, f.width, h), isMenuBar: true, layer: 24) }

private func coverageChecks() {
    let one = rect(0, 0, 1920, 1080), two = rect(1920, 0, 2560, 1440), notch = rect(0, 0, 1728, 1117)
    func run(_ s: [FullScreen.Screen], _ w: [W], front: pid_t? = app, _ c: FullScreen.Context = .init()) -> FullScreen.Coverage {
        FullScreen.coverage(screens: s, windows: w, frontPID: front, ownPID: own, context: c, isRegular: { $0 != overlay })
    }
    func native(_ i: Int...) -> FullScreen.Coverage { .init(native: Set(i)) }
    func edgeless(_ i: Int...) -> FullScreen.Coverage { .init(borderless: Set(i)) }
    let none = FullScreen.Coverage()
    let s1 = FullScreen.Screen(frame: one), s2 = FullScreen.Screen(frame: two, isMain: false), sn = FullScreen.Screen(frame: notch, safeTop: 32)
    let s1gone = FullScreen.Screen(frame: one, desktopGone: true), s2gone = FullScreen.Screen(frame: two, isMain: false, desktopGone: true)
    let snGone = FullScreen.Screen(frame: notch, safeTop: 32, desktopGone: true)
    let mail = win(app, rect(100, 100, 900, 700))

    Check.equal("полный экран на втором не трогает первый", run([s1, s2], [mail, bar(one), win(other, two)]), native(1))
    Check.equal("вырез: строка меню выехала под указателем", run([snGone], [bar(notch, 33), win(app, rect(0, 0, 1728, 1085))]), native(0))
    Check.equal("вырез: тот же размер, но стол на месте", run([sn], [bar(notch, 33), win(app, rect(0, 0, 1728, 1085))]), none)

    // игра или фильм без рамки
    let game = win(other, two)
    Check.equal("фильм без рамки на втором, работают на первом", run([s1, s2], [mail, bar(one), bar(two), game]), edgeless(1))
    Check.equal("над фильмом небольшое окно", run([s1, s2], [win(app, rect(2000, 100, 700, 500)), bar(one), bar(two), game]), edgeless(1))
    Check.equal("игру закрыли большим окном", run([s1, s2], [win(app, rect(2000, 100, 2000, 1200)), bar(one), bar(two), game]), none)
    Check.equal("прозрачная накладка служебной программы не считается", run([s1], [mail, bar(one), win(overlay, one)]), none)
    Check.equal("плеер «поверх всех окон»", run([s1], [win(app, one, layer: 3), bar(one)]), edgeless(0))
    Check.equal("показ презентации выше строки меню, интерфейс убран", run([s1], [win(app, one, layer: 1000)], .init(frontHidesUI: true)), edgeless(0))
    Check.equal("накладка активной программы, строка меню на месте", run([s1], [win(app, one, layer: 1000), bar(one)]), none)
    Check.equal("игра захватила экран", run([s1], [win(app, one, layer: Int(CGShieldingWindowLevel())), bar(one)]), edgeless(0))

    // мониторы без отдельных Spaces: на втором строки меню нет никогда
    let shared = FullScreen.Context(separateSpaces: false)
    Check.equal("общий Space: окно развернуто на втором", run([s1, s2], [win(app, two), bar(one)], shared), none)
    Check.equal("общий Space: оно же в фоне", run([s1, s2], [mail, win(other, two), bar(one)], shared), none)
    Check.equal("общий Space: игра на втором убрала интерфейс", run([s1, s2], [win(app, two), bar(one)], .init(separateSpaces: false, frontHidesUI: true)), edgeless(1))
    Check.equal("общий Space: полный экран на втором", run([s1, s2], [win(app, two)], shared), native(1))
    Check.equal("общий Space: полный экран на первом, второй горит", run([s1, s2], [win(app, one)], shared), native(0))
    Check.equal("общий Space: стола на втором больше нет", run([s1, s2gone], [win(app, two), bar(one)], shared), native(1))

    // строка меню прячется сама
    let auto = FullScreen.Context(menuBarAutoHides: true), autoFront = FullScreen.Context(menuBarAutoHides: true, frontFullScreen: true)
    let halves = [win(app, rect(0, 0, 955, 1080)), win(other, rect(965, 0, 955, 1080))]
    Check.equal("строка меню прячется: развернутое окно", run([s1], [win(app, one)], auto), none)
    Check.equal("строка меню прячется: полный экран, признак macOS", run([s1], [win(app, one)], autoFront), native(0))
    Check.equal("строка меню прячется: полный экран, стола нет", run([s1gone], [win(other, one)], auto), native(0))
    Check.equal("строка меню прячется: Split View, стола нет", run([s1gone], halves, auto), native(0))

    // строка меню видна и в полном экране
    let always = FullScreen.Context(menuBarInFullScreen: true), alwaysFront = FullScreen.Context(menuBarInFullScreen: true, frontFullScreen: true)
    let under = rect(0, 0, 1920, 1056)
    Check.equal("строка меню всегда: полный экран под ней", run([s1], [win(app, under), bar(one)], alwaysFront), native(0))
    Check.equal("строка меню всегда: развернутое окно при скрытом Dock", run([s1], [win(app, under), bar(one)], always), none)
    Check.equal("строка меню всегда: фильм на соседнем экране",
                run([s1gone, s2], [win(app, rect(2000, 100, 700, 500)), win(other, under), bar(one), bar(two)], always), native(0))

    // Stage Manager и Mission Control: строка меню и стол на месте, окна меньше экрана
    Check.equal("Stage Manager: окно рядом с полосой программ", run([s1], [win(app, rect(130, 0, 1790, 1056)), bar(one)]), none)
    Check.equal("пустой стол", run([s1, s2], [bar(one), bar(two)], front: nil), none)

    // разбор списка
    func raw(_ pid: Int32, _ layer: Int, _ n: String, _ r: CGRect) -> [String: Any] {
        [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer, kCGWindowOwnerName as String: n,
         kCGWindowBounds as String: ["X": r.minX, "Y": r.minY, "Width": r.width, "Height": r.height]]
    }
    let desk = Int(CGWindowLevelForKey(.desktopIconWindow))
    let list = [raw(2, 25, "Control Centre", rect(1300, 0, 40, 24)), raw(5, 101, "Меню", rect(300, 24, 300, 700)), raw(6, 1000, "Показ", one),
                raw(3, desk, "Finder", one), raw(4, desk - 21, "Dock", one)]
    Check.equal("список: значки и меню отброшены, показ остался", FullScreen.windows(from: list, mainHeight: 1080).map(\.pid), [6])
    Check.equal("список: рабочий стол найден", FullScreen.desktops(from: list, mainHeight: 1080), [one])
}

private func toppedOutChecks() {
    let a = Fake.display("A", 1920, 1080, main: true), b = Fake.display("B", x: 1920, y: 200, 2560, 1440)
    func run(_ w: [W], front: pid_t? = app) -> Set<String> { FullScreen.toppedOut(displays: [a, b], windows: w, frontPID: front, ownPID: own) }
    let browser = win(other, rect(0, 0, 1920, 1055)), code = win(app, rect(1920, 200, 2560, 1415)), note = win(app, rect(2100, 400, 800, 600))
    Check.equal("оба экрана с развернутыми окнами", run([code, browser]), ["A", "B"])
    Check.equal("перешли на второй монитор, браузер на первом остался", run([note, browser]), ["A"])
    Check.equal("маленькое окно активной программы над развернутым", run([win(app, rect(200, 200, 700, 500)), browser]), [])
    Check.equal("открыты настройки Glowrim", run([browser], front: own), [])
    Check.equal("окно заходит с соседнего экрана краем", run([win(app, rect(1880, 0, 1700, 1055))]), [])
    Check.equal("окно не доходит до строки меню", run([win(app, rect(0, 0, 1920, 900))]), [])
}
