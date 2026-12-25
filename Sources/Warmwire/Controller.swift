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
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensChanged()
        }
        // За время сна монитор могли отключить: сверяем экраны раньше, чем гирлянда снова покажется.
        // Подписка стоит до observeWorkspace, поэтому срабатывает первой.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, !self.screens.isEmpty else { return }
            self.rebuild()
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

        topTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkDisplays(); self?.checkTopWindow(); self?.checkTyping()
        }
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

    // MARK: экраны

    /// Откуда берутся экраны и Dock; проверки подставляют искусственные.
    var readDisplays: () -> [DisplayInfo] = DisplayInfo.current
    var readDock: () -> DockContents = DockContents.read
    var fingerprint: () -> [CGRect] = DisplayInfo.fingerprint
    /// Показ пересобранного экрана на месте прежнего.
    var present: (ScreenGarland) -> Void = { $0.setVisible(true, animated: false) }

    /// Подключенные экраны, включая те, где гирлянда выключена.
    private(set) var displays: [DisplayInfo] = []
    var onDisplaysChange: (([DisplayInfo]) -> Void)?
    /// Что построено, в том же порядке, что screens.
    private(set) var slots: [DisplaySlot] = []
    private var screenWork: DispatchWorkItem?
    private var burst = EventBurst()
    private var seenFingerprint: [CGRect] = []

    /// Подключили, отключили или подвинули монитор, сменили разрешение, Dock переехал.
    func screensChanged() {
        // Окна исчезнувшего монитора macOS переносит на оставшийся: убираем их сразу, не дожидаясь конца пачки событий
        let here = Set(readDisplays().map(\.id))
        let pairs = Array(zip(slots, screens))
        for (slot, s) in pairs where !here.contains(slot.id) { retire(s) }
        let left = pairs.filter { here.contains($0.0.id) }
        slots = left.map(\.0)
        screens = left.map(\.1)
        screenWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.rebuild() }
        screenWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + burst.delay(at: ProcessInfo.processInfo.systemUptime), execute: w)
    }

    /// Страховка раз в секунду, пока гирлянда видна: событие о переезде Dock на другой экран macOS не обещает.
    private func checkDisplays() {
        guard screenWork == nil, screens.contains(where: { !$0.suppressed }), fingerprint() != seenFingerprint else { return }
        screensChanged()
    }

    /// Запустили или закрыли программу: Dock мог стать шире. Экраны с прежней раскладкой не трогаем.
    func rebuildIfDockChanged() { rebuild() }

    private func retire(_ s: ScreenGarland) {
        LightDriver.shared.remove(key: s)
        for p in s.panels { unhoverWork.removeValue(forKey: ObjectIdentifier(p))?.cancel() }
        s.close()
    }

    // MARK: построение и применение

    /// Приводит окна к текущим экранам и настройкам. Экраны, где ничего не изменилось, не трогает.
    func rebuild() {
        screenWork?.cancel()
        screenWork = nil
        burst.reset()
        seenFingerprint = fingerprint()
        let all = readDisplays()
        if all != displays { displays = all; onDisplaysChange?(all) }

        let dock = readDock()
        let pieces = assets.pieces(for: settings.effectiveModel)
        let next = DisplayPlan.slots(all: all, mode: settings.displayMode, off: settings.displaysOff,
                                     usesSign: settings.sign != .none || settings.notchLights, metrics: pieces.metrics,
                                     edges: settings.effectiveEdges, thickness: settings.thickness,
                                     dock: { DockInfo.make(display: $0, contents: dock) })
        let plan = DisplayPlan.diff(old: slots, new: next, contentChanged: buildKey != builtKey)
        builtKey = buildKey
        selectedKey = selectKey

        let old = Dictionary(uniqueKeysWithValues: zip(slots.map(\.id), screens))
        let keep = Set(plan.keep)
        var fresh: [ScreenGarland] = []
        screens = next.map { slot in
            if keep.contains(slot.id), let s = old[slot.id] { return s }
            let s = ScreenGarland(display: slot.display, dock: slot.dock, pieces: pieces, settings: settings, lightBackdrop: lightBackdrop,
                                  hostsSign: slot.hostsSign, seed: slot.display.seed)
            // Пересборка без гашения: новые окна встают на место видимых. Спрятанный экран (фильм, презентация) остается спрятанным.
            if let was = old[slot.id], !was.suppressed { s.suppressed = false }
            fresh.append(s)
            return s
        }
        slots = next
        if !fresh.isEmpty {
            applyBrightness(fresh)
            applyBlink(fresh, ignite: ignitePending)
            ignitePending = false
            if keep.isEmpty { appliedKey = applyKey }
            for s in fresh where !s.suppressed { present(s) }
        }
        for (id, s) in old where !keep.contains(id) { retire(s) }
        sync(force: old.isEmpty)      // добавленные экраны проявит проверка видимости
        if !plan.isEmpty { checkTopWindow() }
    }

    private func applyBrightness(_ list: [ScreenGarland]) {
        let b = Float(settings.brightness)
        for s in list { (s.lightHolders + s.glowHolders).forEach { $0.opacity = b } }   // подпись ползунка = настоящая яркость огней и отсвета
    }

    private func applyBlink(_ list: [ScreenGarland], ignite: Bool) {
        for s in list {
            Blink.apply(key: s, mode: shownMode, speed: settings.speed, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: eco,
                        reduceMotion: reduceMotion, ignite: ignite)
        }
    }

    /// Выбор экранов отдельно от вида: включение одного монитора не пересобирает остальные.
    private var selectKey: String { "\(settings.displayMode.rawValue)|\(settings.displaysOff.sorted().joined(separator: ","))" }
    private var selectedKey = ""
    private var buildKey: String { "\(settings.effectiveModel)|\(settings.thickness.rawValue)|\(settings.effectiveEdges.rawValue)|\(lightBackdrop)|\(settings.sign.rawValue)|\(settings.notchLights)" }
    private var applyKey: String { "\(shownMode.rawValue)|\(settings.speed.rawValue)|\(eco)|\(reduceMotion)" }
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func sync(force: Bool = false) {
        if buildKey != builtKey || selectKey != selectedKey { rebuild(); return }
        applyBrightness(screens)
        if applyKey != appliedKey {
            appliedKey = applyKey
            applyBlink(screens, ignite: false)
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
