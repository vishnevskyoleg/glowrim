import AppKit

/// Случайные цепочки событий: кабель, блокировка, выключатель, настройки, питание. Когда все улеглось, на экране должно быть
/// ровно то, что положено. Другие цепочки: fastcheck -only события -soakSeed 2 -soakRounds 12
@MainActor func soakChecks() {
    Check.group("События")
    let probe = GarlandPanel.probe
    var shown = Set<ObjectIdentifier>()
    GarlandPanel.probe = { p, on in if on { shown.insert(ObjectIdentifier(p)) } else { shown.remove(ObjectIdentifier(p)) } }
    defer { GarlandPanel.probe = probe }
    let ud = UserDefaults.standard
    let seed = max(1, ud.integer(forKey: "soakSeed")), rounds = max(2, ud.integer(forKey: "soakRounds"))
    var rng = SplitMix(seed: UInt64(seed) &* 7919)
    func pick(_ n: Int) -> Int { min(n - 1, Int(rng.next() * Double(n))) }

    let all = [Fake.display("A", 1000, 640, scale: 1, main: true), Fake.display("B", x: 1000, y: -60, 900, 600, scale: 1),
               Fake.display("C", x: -600, y: 20, 600, 800, scale: 1), Fake.display("B", x: 1000, y: 0, 800, 600, scale: 1)]
    let sets = [[0], [0, 1], [0, 1, 2], [1], [0, 3], [], [2, 0]]
    let s = Settings()
    s.enabled = true; s.hiddenUntil = nil; s.previewModel = nil; s.previewMode = nil; s.calmUntil = nil; s.calmWhileTyping = false
    s.model = "spruce"; s.edges = .all; s.thickness = .thin; s.backdrop = .dark; s.sign = .none; s.notchLights = false
    s.autoHideFullScreen = false; s.hideOnCalls = false; s.mode = .steady
    let g = GarlandController(settings: s)
    var now = [all[0]], locked = false
    g.readDisplays = { now }
    g.readDock = { DockContents(tile: 48, icons: 5, separators: 1) }
    g.fingerprint = { [] }
    g.isConnected = { _ in false }
    g.pointerLocation = { .zero }
    g.rebuild()
    func wait(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }

    let acts: [(String, () -> Void)] = [
        ("кабель", { now = sets[pick(sets.count)].map { all[$0] }; g.screensChanged() }),
        ("блокировка", { locked = true; g.watch.perform(Selector(("screenLocked"))) }),
        ("разблокировка", { locked = false; g.watch.perform(Selector(("screenUnlocked"))) }),
        ("выключатель", { GarlandController.viaSwitch = true; s.setSwitched(!s.switchedOn) }),
        ("клавиши", { s.setSwitched(!s.switchedOn) }),
        ("вид", { s.model = ["spruce", "fir"][pick(2)] }),
        ("края", { s.edges = Edges.allCases[pick(3)] }),
        ("режим", { s.mode = [.steady, .chase, .festive][pick(3)] }),
        ("питание", { g.eco.toggle(); g.sync() }),
    ]
    for round in 1...rounds {
        var log: [String] = []
        for _ in 0..<(3 + pick(8)) {
            let a = acts[pick(acts.count)], pause = [0, 0.02, 0.1, 0.3, 0.7][pick(5)]
            log.append("\(a.0) +\(pause)"); a.1(); wait(pause)
        }
        wait(2.9)      // дольше всего уходит волна гашения: 1,6 с и уход окна
        // Блокировка здесь подставная. Живое событие macOS через 2 с заставляет программу свериться с системой и снять ее, это верно.
        if locked && !g.watch.locked { locked = false; print("  блокировка снята сверкой с системой: \(seed).\(round)") }
        let want = s.enabled && !locked, name = "цепочка \(seed).\(round) [\(log.joined(separator: ", "))]"
        let panels = g.screens.flatMap(\.panels), ids = Set(panels.map(ObjectIdentifier.init))
        Check.equal("\(name): блокировка", g.watch.locked, locked)
        Check.equal("\(name): экраны", g.screens.map(\.display), now)
        Check.equal("\(name): окон на экране", shown.count, want ? panels.count : 0)
        Check.ok("\(name): чужих окон нет", shown.isSubset(of: ids))
        if want && !now.isEmpty {
            Check.ok("\(name): окна непрозрачны", panels.allSatisfy { $0.alphaValue > 0.99 })
            Check.ok("\(name): огни горят", g.screens.allSatisfy { $0.units.map(\.ember.opacity).reduce(0, +) / Float(max(1, $0.units.count)) > 0.15 })
            Check.ok("\(name): свет идет", !LightDriver.shared.paused)
        } else {
            Check.ok("\(name): спрятано, ничего не считается", LightDriver.shared.paused && !LightDriver.shared.isTicking && g.watch.pollTimer == nil)
        }
    }
    now = []; g.rebuild()
}
