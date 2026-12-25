import AppKit
import Combine
import IOKit.ps

/// Связывает настройки, экраны и анимации.
final class GarlandController {
    let assets = Assets()
    let settings: Settings
    private var screens: [ScreenGarland] = []
    private var bag = Set<AnyCancellable>()
    private var builtKey = ""
    private var appliedKey = ""
    private var powerSource: CFRunLoopSource?
    private(set) var eco = false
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
        let wnc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                  NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            wnc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                self?.checkVisibility()
                self?.checkTopWindow()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.checkVisibility(); self?.checkTopWindow() }
                // переход в полный экран анимируется: после него строка меню уже точно убрана
                if n == NSWorkspace.activeSpaceDidChangeNotification { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.checkVisibility() } }
                if n == NSWorkspace.didLaunchApplicationNotification || n == NSWorkspace.didTerminateApplicationNotification {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self?.rebuildIfDockChanged() }   // ширина Dock
                }
            }
        }
        // «Уменьшить движение» включили или выключили на ходу — сразу ровный свет или обратно
        wnc.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sync()
        }
        wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.displaysAsleep = true
            self.screens.forEach { $0.setVisible(false, animated: false); $0.suppressed = true }
            LightDriver.shared.paused = true
        }
        wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.displaysAsleep = false
            self?.checkVisibility(force: true)
        }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
                                                            object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.sync() }
        }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<GarlandController>.fromOpaque(ctx).takeUnretainedValue().powerChanged()
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSource = src
        }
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

    // MARK: верхняя гирлянда уезжает под строку меню, когда активное окно развернуто до верха экрана

    private func checkTopWindow() {
        if !screens.isEmpty && screens.allSatisfy({ $0.suppressed }) { return }   // гирлянда спрятана везде — список окон не опрашиваем
        guard settings.effectiveEdges.top, let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            screens.forEach { $0.slideTop(up: false) }
            return
        }
        let win = list.first { ($0[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }
        let mainH = NSScreen.screens.first?.frame.height ?? 0
        for s in screens {
            var up = false
            if let b = win?[kCGWindowBounds as String] as? [String: CGFloat] {
                let f = s.screen.frame
                let menuH = f.maxY - s.screen.visibleFrame.maxY
                let top = mainH - (b["Y"] ?? 0)
                let x = b["X"] ?? 0, w = b["Width"] ?? 0
                up = abs(top - (f.maxY - menuH)) < 4 && x < f.maxX && x + w > f.minX && w > f.width * 0.85
            }
            s.slideTop(up: up)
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

    static func computeEco() -> Bool {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        var onBattery = false
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? {
            onBattery = type == kIOPSBatteryPowerValue
        }
        return lowPower || onBattery
    }

    private func powerChanged() {
        let e = GarlandController.computeEco()
        if e != eco { eco = e; appliedKey = ""; sync() }
        // батарея ниже 20% — предложить спокойный режим (один раз)
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                   let cap = d[kIOPSCurrentCapacityKey] as? Int, let state = d[kIOPSPowerSourceStateKey] as? String,
                   state == kIOPSBatteryPowerValue, cap < 20 {
                    DispatchQueue.main.async { self.onBatteryLow?() }
                }
            }
        }
    }

    private var dockKey = ""
    private func currentDockKey() -> String {
        NSScreen.screens.map { s in let d = DockInfo.read(screen: s); return "\(d.side):\(Int(d.length))" }.joined(separator: ",")
    }
    private func rebuildIfDockChanged() {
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
        for (i, s) in NSScreen.screens.enumerated() {
            screens.append(ScreenGarland(screen: s, pieces: pieces, settings: settings, lightBackdrop: lightBackdrop, screenIndex: i))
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

    private var buildKey: String { "\(settings.effectiveModel)|\(settings.thickness.rawValue)|\(settings.effectiveEdges.rawValue)|\(lightBackdrop)|\(settings.sign.rawValue)|\(settings.notchLights)" }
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

    static let callApps: Set<String> = ["us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.FaceTime",
                                        "com.cisco.webexmeetingsapp"]

    /// Экран погашен: гирлянду не показываем и огни не считаем, даже если сменилось активное приложение.
    private(set) var displaysAsleep = false

    /// Видимость: выключатель, «спрятать на время», полноэкранное приложение на этом экране, созвон.
    func checkVisibility(force: Bool = false) {
        var fullScreens = Set<Int>()
        let front = NSWorkspace.shared.frontmostApplication
        if settings.autoHideFullScreen,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            fullScreens = FullScreen.covered(
                screens: screens.map { FullScreen.Screen(frame: $0.screen.frame, safeTop: $0.screen.safeAreaInsets.top) },
                windows: FullScreen.windows(from: list, mainHeight: NSScreen.screens.first?.frame.height ?? 0),
                frontPID: front?.processIdentifier, ownPID: ProcessInfo.processInfo.processIdentifier)
        }
        // Проверено: Zoom держит большое окно на экране и вне звонка, а камера включена постоянно,
        // поэтому надежно определяется только «приложение созвона впереди». Подпись галочки говорит именно это.
        reason = nil
        let inCall = settings.hideOnCalls && GarlandController.callApps.contains(front?.bundleIdentifier ?? "")
        let tempHidden = settings.hiddenUntil.map { $0 > Date() } ?? false
        let userHidden = !settings.enabled || tempHidden
        if !settings.enabled { reason = nil }
        else if tempHidden { reason = .until(settings.hiddenUntil!) }
        else if inCall { reason = .call }
        else if fullScreens.count == screens.count && !screens.isEmpty { reason = .fullScreen }
        let wave = GarlandController.viaSwitch
        GarlandController.viaSwitch = false
        for (i, s) in screens.enumerated() {
            let want = !displaysAsleep && !userHidden && !fullScreens.contains(i) && !inCall
            guard force || want == s.suppressed else { continue }
            let wasHidden = s.suppressed
            s.suppressed = !want
            if want {
                if wave && wasHidden {
                    // выключатель в окне: огни зажигаются волной по периметру
                    s.setVisible(true, animated: false)
                    Blink.apply(key: s, mode: shownMode, speed: settings.speed, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: eco,
                                reduceMotion: reduceMotion, ignite: true)
                } else {
                    s.setVisible(true, animated: true, duration: 0.25)
                }
            } else if userHidden && wave {
                // выключатель в окне: огни гаснут волной, затем гирлянда уходит
                LightDriver.shared.fadeOut(key: s)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak s] in
                    guard let s, s.suppressed else { return }
                    s.setVisible(false, animated: true, duration: 0.2)
                }
            } else {
                s.setVisible(false, animated: true, duration: 0.25)      // ⌃⌥⌘G, меню, автоскрытие — быстро
            }
        }
        // таймер огней не крутится вхолостую, пока гирлянда спрятана везде (после волны гашения)
        if !screens.isEmpty && screens.allSatisfy({ $0.suppressed }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
                guard let self, self.screens.allSatisfy({ $0.suppressed }) else { return }
                LightDriver.shared.paused = true
            }
        } else if LightDriver.shared.paused && !displaysAsleep {
            LightDriver.shared.paused = false
            LightDriver.shared.tick()
        }
        let text: String?
        switch reason {
        case .until(let d)?: text = "\(L("Спрятана до")) \(d.formatted(date: .omitted, time: .shortened))"
        case .call?: text = L("Спрятана: идет созвон")
        case .fullScreen?: text = L("Спрятана: полноэкранное приложение")
        case nil: text = nil
        }
        if GarlandStatus.shared.reasonText != text { GarlandStatus.shared.reasonText = text }
        GarlandStatus.shared.visible = settings.enabled && (reason.map { _ in false } ?? true)
        onStateChange?()
    }

    // MARK: «Тише, пока печатаю» — без разрешений: время с последнего нажатия клавиши
    private var typingSince: Date?
    func checkTyping() {
        guard settings.calmWhileTyping else { if settings.typingNow { settings.typingNow = false }; return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if idle < 1.5 {
            if typingSince == nil { typingSince = Date() }
            if !settings.typingNow, Date().timeIntervalSince(typingSince!) >= 3 { settings.typingNow = true }
        } else if idle >= 10 {
            typingSince = nil
            if settings.typingNow { settings.typingNow = false }
        } else if idle >= 1.5 && !settings.typingNow {
            typingSince = nil
        }
    }

    /// Почему гирлянда сейчас не видна (для выключателя в окне).
    enum HiddenReason { case until(Date), call, fullScreen }
    private(set) var reason: HiddenReason?
    var onStateChange: (() -> Void)?
    /// Изменение пришло от выключателя в окне — тогда гашение и зажигание волной; иначе быстро (0,25 с).
    static var viaSwitch = false

    var unitCount: Int { screens.reduce(0) { $0 + $1.units.count } }
    var glowBucketCount: Int { screens.reduce(0) { $0 + $1.glowBuckets.count } }
}
