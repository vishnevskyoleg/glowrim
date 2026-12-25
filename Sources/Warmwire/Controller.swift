import AppKit
import Combine

/// Связывает настройки, экраны и анимации.
final class GarlandController {
    let assets = Assets()
    let settings: Settings
    var screens: [ScreenGarland] = []
    private var bag = Set<AnyCancellable>()
    private var builtKey = ""
    var appliedKey = ""
    var powerSource: CFRunLoopSource?
    var eco = false
    private var ignitePending = true
    private var shuffleTimer: Timer?, hiddenTimer: Timer?, topTimer: Timer?
    private var shuffleIndex = Int.random(in: 0..<6)
    var onBatteryLow: (() -> Void)?
    private(set) var mouseMonitor: Any?

    /// Режим съемки (⌃⌥⌘R, только с ключом запуска -testReplay YES): заново проиграть зажигание волной — чистый кадр для ролика.
    func replayIgnition() {
        // чистый кадр: курсор прячется до первого движения мыши (для этого приложение на миг становится активным, окон не открывает)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { NSCursor.setHiddenUntilMouseMoves(true) }
        for s in screens where !s.suppressed {
            Blink.apply(key: s, mode: shownMode, speed: settings.speed, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: eco,
                        reduceMotion: reduceMotion, ignite: true)
        }
    }

    /// Режим, который реально показывается (предпросмотр, «Случайно»).
    var shownMode: BlinkMode {
        let m = settings.effectiveMode
        return m == .shuffle ? BlinkMode.playable[shuffleIndex % BlinkMode.playable.count] : m
    }

    init(settings: Settings) {
        self.settings = settings
        settings.changed
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &bag)

        let nc = NotificationCenter.default
        // склейка: при подключении монитора уведомления идут пачкой — пересобираем один раз через 300 мс
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenWork?.cancel()
            let w = DispatchWorkItem { self?.rebuild() }
            self?.screenWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
        }
        nc.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.powerChanged()
        }
        observeWorkspace()
        observePower()
        eco = GarlandController.computeEco()
        // Полупрозрачность под указателем: глобальный монитор движения мыши (только чтение, клики не перехватываются).
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved(NSEvent.mouseLocation) }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler)
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { e in handler(e); return e }

        topTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.checkTopWindow(); self?.checkTyping() }
        topTimer?.tolerance = 0.5
        shuffleTimer = Timer.scheduledTimer(withTimeInterval: 240, repeats: true) { [weak self] _ in
            guard let self, self.settings.mode == .shuffle else { return }
            self.shuffleIndex += 1
            self.sync()
        }
        hiddenTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let u = self.settings.hiddenUntil, u <= Date() { self.settings.hiddenUntil = nil }
            if let c = self.settings.calmUntil, c <= Date() { self.settings.calmUntil = nil }   // «спокойный час» закончился
        }
    }

    // MARK: наведение указателя

    private var unhoverWork: [ObjectIdentifier: DispatchWorkItem] = [:]
    private var screenWork: DispatchWorkItem?

    /// Полупрозрачен только участок ~300 pt около указателя; возвращается через 0,6 с после ухода.
    private static let noHover = UserDefaults.standard.bool(forKey: "testNoHover")   // кадры для пресс-кита

    private func mouseMoved(_ p: NSPoint) {
        if Self.noHover { return }
        for s in screens where !s.suppressed {
            for (panel, r) in s.hoverRects {
                guard let mask = s.hoverMasks[panel] else { continue }
                let id = ObjectIdentifier(panel)
                if r.contains(p) {
                    unhoverWork[id]?.cancel(); unhoverWork[id] = nil
                    mask.show(at: CGPoint(x: p.x - panel.frame.minX, y: p.y - panel.frame.minY))
                } else if mask.active, unhoverWork[id] == nil {
                    let w = DispatchWorkItem { [weak self] in mask.hide(); self?.unhoverWork[id] = nil }
                    unhoverWork[id] = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
                }
            }
        }
    }

    // MARK: фон, питание

    var lightBackdrop: Bool {
        switch settings.backdrop {
        case .dark: return false
        case .light: return true
        case .auto: return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua
        }
    }

    private var dockKey = ""
    private func currentDockKey() -> String {
        DisplayInfo.current().map { s in let d = DockInfo.read(display: s); return "\(d.side):\(Int(d.length))" }.joined(separator: ",")
    }
    func rebuildIfDockChanged() {
        if currentDockKey() != dockKey { rebuild() }
    }

    // MARK: построение и применение

    /// Перестройка окон (модель, толщина, края, фон, экраны, Dock).
    func rebuild() {
        // Пересборка без гашения: новые окна показываются сразу, старые закрываются после.
        let old = screens
        let wasVisible = old.contains { !$0.suppressed }
        let first = old.isEmpty
        screens.removeAll()
        let pieces = assets.pieces(for: settings.effectiveModel)
        let all = DisplayInfo.current(), host = DisplaySelection.signHost(all)
        for d in DisplaySelection.active(all, mode: settings.displayMode, off: settings.displaysOff) {
            screens.append(ScreenGarland(display: d, dock: DockInfo.read(display: d), pieces: pieces, settings: settings, lightBackdrop: lightBackdrop,
                                         hostsSign: d.id == host?.id, seed: all.firstIndex(of: d) ?? 0))
        }
        dockKey = currentDockKey()
        builtKey = buildKey
        appliedKey = ""
        if !first && wasVisible {
            // применить мигание и показать новые окна мгновенно, затем убрать старые
            for s in screens {
                Blink.apply(key: s, mode: shownMode, speed: settings.speed, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: eco,
                            reduceMotion: reduceMotion, ignite: false)
                s.suppressed = false
                s.setVisible(true, animated: false)
            }
            appliedKey = applyKey
        }
        for s in old { LightDriver.shared.remove(key: s); s.close() }
        sync(force: first)
        checkTopWindow()
    }

    private var buildKey: String { "\(settings.effectiveModel)|\(settings.thickness.rawValue)|\(settings.effectiveEdges.rawValue)|\(lightBackdrop)|\(settings.sign.rawValue)|\(settings.notchLights)|\(settings.displayMode.rawValue)|\(settings.displaysOff.sorted().joined(separator: ","))" }
    private var applyKey: String { "\(shownMode.rawValue)|\(settings.speed.rawValue)|\(eco)|\(reduceMotion)" }
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func sync(force: Bool = false) {
        if buildKey != builtKey { rebuild(); return }
        let b = Float(settings.brightness)
        for s in screens { (s.lightHolders + s.glowHolders).forEach { $0.opacity = b } }   // подпись ползунка = настоящая яркость огней и отсвета
        if applyKey != appliedKey {
            appliedKey = applyKey
            for s in screens {
                Blink.apply(key: s, mode: shownMode, speed: settings.speed, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: eco,
                            reduceMotion: reduceMotion, ignite: ignitePending)
            }
            ignitePending = false
            if UserDefaults.standard.bool(forKey: "testDebug") {
                for d in [3.0, 3.3, 3.6, 3.9] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                        guard let s = self?.screens.first else { return }
                        let sign = s.units.filter { $0.family >= 900_000 }.prefix(4).map { String(format: "%.2f", $0.ember.opacity) }
                        let g = s.units.prefix(4).map { String(format: "%.2f", $0.ember.opacity) }
                        FileHandle.standardError.write("t+\(d) sign \(sign) garland \(g) n \(s.units.count)\n".data(using: .utf8)!)
                    }
                }
            }
        }
        checkVisibility(force: force)
    }

    /// Экран погашен: гирлянду не показываем и огни не считаем, даже если сменилось активное приложение.
    var displaysAsleep = false
    /// Когда начали печатать («Тише, пока печатаю»).
    var typingSince: Date?


    /// Почему гирлянда сейчас не видна (для выключателя в окне).
    enum HiddenReason { case until(Date), call, fullScreen }
    var reason: HiddenReason?
    var onStateChange: (() -> Void)?
    /// Изменение пришло от выключателя в окне — тогда гашение и зажигание волной; иначе быстро (0,25 с).
    static var viaSwitch = false

    var unitCount: Int { screens.reduce(0) { $0 + $1.units.count } }
    var glowBucketCount: Int { screens.reduce(0) { $0 + $1.glowBuckets.count } }
}
