import AppKit

// MARK: - Решение о видимости: чистая функция, без обращения к системе (проверки: tools/selfcheck/checks/VisibilityChecks.swift)

struct VisibilityInput {
    /// Экраны с гирляндой: все подключенные.
    var displays: [DisplayInfo]
    var now = Date()
    /// Общий выключатель.
    var enabled = true
    /// «Спрятать на час» или «до утра».
    var hiddenUntil: Date?
    /// Настройка «Прятать в полноэкранных приложениях».
    var autoHideFullScreen = true
    /// id экранов под полноэкранной программой: обычный полный экран macOS и окна без рамки.
    var native = Set<String>()
    var borderless = Set<String>()
    /// Впереди программа для звонков, и человек просил в это время прятать.
    var callInFront = false
    var displaysAsleep = false
    /// Экран заблокирован или за Mac сейчас другой пользователь.
    var sessionAway = false
    /// Верхняя гирлянда есть и приподнимается над развернутым окном.
    var topEdge = true
    /// «Тише, пока печатаю».
    var watchesTyping = false
}

struct VisibilityDecision: Equatable {
    enum Reason: Equatable { case off, until(Date), call, fullScreen, away }
    /// id экранов, где гирлянда видна.
    var visible = Set<String>()
    /// Почему ее нет ни на одном экране; nil, если хоть где-то горит.
    var reason: Reason?
    /// Раз в секунду спрашивать список окон.
    var pollWindows = false
    /// Раз в секунду смотреть, печатает ли человек.
    var pollTyping = false
    /// Гирлянда спрятана окном без рамки: о выходе из него macOS может не сообщить, поэтому перепроверяем после щелчка мыши.
    var recheckOnClick = false
    /// Считать огни и следить за указателем.
    var animate: Bool { !visible.isEmpty }
}

enum Visibility {
    /// Причина, которая прячет гирлянду сразу на всех экранах. Пока она есть, список окон не нужен.
    static func globalReason(_ i: VisibilityInput) -> VisibilityDecision.Reason? {
        if i.displaysAsleep || i.sessionAway { return .away }
        if !i.enabled { return .off }
        if let u = i.hiddenUntil, u > i.now { return .until(u) }
        if i.callInFront { return .call }
        return nil
    }

    static func decide(_ i: VisibilityInput) -> VisibilityDecision {
        var out = VisibilityDecision()
        if let r = globalReason(i) { out.reason = r; return out }
        let ids = Set(i.displays.map(\.id))
        let covered: Set<String> = i.autoHideFullScreen ? i.native.union(i.borderless).intersection(ids) : []
        out.visible = ids.subtracting(covered)
        if out.visible.isEmpty && !ids.isEmpty { out.reason = .fullScreen }
        out.recheckOnClick = out.visible.isEmpty && !covered.isDisjoint(with: i.borderless)
        out.pollWindows = !out.visible.isEmpty && (i.autoHideFullScreen || i.topEdge)
        out.pollTyping = !out.visible.isEmpty && i.watchesTyping
        return out
    }

    /// Почему проверяем: пришло событие macOS или подошла секунда опроса.
    enum Trigger { case event, poll }

    struct Covered: Equatable {
        var native = Set<String>(), borderless = Set<String>()
        var all: Set<String> { native.union(borderless) }
    }

    /// Новый набор закрытых экранов с учетом прежнего.
    /// Обычный полный экран снимает только событие macOS: опрос видит строку меню, когда к ней подвели указатель, и ошибся бы.
    static func merge(old: Covered, new: Covered, trigger: Trigger) -> Covered {
        guard trigger == .poll else { return new }
        let native = old.native.union(new.native)
        return Covered(native: native, borderless: new.borderless.subtracting(native))
    }
}

// MARK: - Наблюдение: сон, блокировка, смена пользователя, опрос окон

/// Состояние, от которого зависит видимость. Живет столько же, сколько контроллер.
final class VisibilityWatch: NSObject {
    private weak var garland: GarlandController?
    /// Экран погашен: гирлянду не показываем и огни не считаем, даже если сменилась активная программа.
    private(set) var displaysAsleep = false
    var locked = false
    var switchedOut = false
    var sessionAway: Bool { locked || switchedOut }
    private var awaySince = Date.distantPast
    /// Когда начали печатать («Тише, пока печатаю»).
    var typingSince: Date?

    fileprivate(set) var covered = Visibility.Covered()
    private var unconfirmed: Visibility.Covered?       // опрос увидел перемену, ждем повторной проверки
    private var desktopSeen = Set<String>()            // экраны, где рабочий стол уже был виден
    fileprivate var faded = Set<ObjectIdentifier>()    // гирлянды, погашенные волной
    fileprivate var turns: [ObjectIdentifier: Int] = [:]   // номер последнего переключения: устаревшие отложенные действия молчат
    private(set) var pollTimer: Timer?
    private var soon = false
    private var settle: DispatchWorkItem?, late: DispatchWorkItem?, wake: DispatchWorkItem?, pause: DispatchWorkItem?, dock: DispatchWorkItem?
    private var options: NSKeyValueObservation?
    fileprivate var pointer: [Any] = []
    private var clicks: Any?
    private var lastClickCheck = Date.distantPast
    private var decision = VisibilityDecision()
    /// Сколько раз спрашивали список окон (для проверок).
    private(set) var windowQueries = 0

    func start(_ g: GarlandController) {
        garland = g
        let wnc = NSWorkspace.shared.notificationCenter
        func on(_ n: Notification.Name, _ f: @escaping (VisibilityWatch) -> Void) {
            wnc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in if let self { f(self) } }
        }
        on(NSWorkspace.activeSpaceDidChangeNotification) { $0.changed(space: true) }
        on(NSWorkspace.didActivateApplicationNotification) { $0.changed() }
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            on(n) { $0.changed(); $0.dockMayChange() }
        }
        // «Уменьшить движение» включили или выключили на ходу: сразу ровный свет или обратно
        on(NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { $0.garland?.sync() }
        on(NSWorkspace.screensDidSleepNotification) { $0.displaysAsleep = true; $0.wentAway() }
        on(NSWorkspace.screensDidWakeNotification) { $0.displaysAsleep = false; $0.cameBack() }
        on(NSWorkspace.sessionDidResignActiveNotification) { $0.switchedOut = true; $0.wentAway() }
        on(NSWorkspace.sessionDidBecomeActiveNotification) { $0.switchedOut = false; $0.cameBack() }
        // Блокировка приходит общей рассылкой macOS; без deliverImmediately фоновая программа может получить ее с опозданием
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(screenLocked), name: Notification.Name("com.apple.screenIsLocked"), object: nil,
                        suspensionBehavior: .deliverImmediately)
        dnc.addObserver(self, selector: #selector(screenUnlocked), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil,
                        suspensionBehavior: .deliverImmediately)
        dnc.addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.garland?.sync() }
        }
        // Игра, плеер или презентация убрали строку меню либо вернули ее: Space и активная программа при этом не меняются
        options = NSApplication.shared.observe(\.currentSystemPresentationOptions, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.changed() }
        }
        if let s = VisibilityWatch.session() { switchedOut = !s.onConsole; locked = s.locked }     // запустились за экраном блокировки
    }

    @objc private func screenLocked() { DispatchQueue.main.async { self.locked = true; self.wentAway() } }
    @objc private func screenUnlocked() { DispatchQueue.main.async { self.locked = false; self.cameBack() } }

    /// Сеанс на экране и не заблокирован ли он. nil, если macOS не ответила.
    static func session() -> (onConsole: Bool, locked: Bool)? {
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        return (d["kCGSSessionOnConsoleKey"] as? Bool ?? true, d["CGSSessionScreenIsLocked"] as? Bool ?? false)
    }

    // MARK: ушли и вернулись

    private func wentAway() {
        awaySince = Date()
        for w in [wake, settle, late] { w?.cancel() }
        wake = nil
        guard let garland else { return }
        // Экран уже погашен или закрыт: прячем без анимации
        for s in garland.screens { s.suppressed = true; s.setVisible(false, animated: false) }
        garland.checkVisibility()
    }

    /// После сна события экранов приходят пачкой. Ждем, пока они улягутся, и показываем гирлянду один раз.
    private func cameBack() {
        awaySince = Date()
        wake?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.wake = nil
            if !self.displaysAsleep && !self.sessionAway { self.changed(space: true) }
        }
        wake = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    /// Возврат еще идет: гирлянду покажет cameBack.
    var settling: Bool { wake != nil }

    /// Потерянное уведомление не должно оставить гирлянду спрятанной навсегда: пришло событие, а мы думаем, что экран закрыт,
    /// значит, сверяемся с системой.
    private func healFlags() {
        guard Date().timeIntervalSince(awaySince) > 2 else { return }
        if displaysAsleep, CGDisplayIsAsleep(CGMainDisplayID()) == 0 { displaysAsleep = false }
        if sessionAway, let s = VisibilityWatch.session() { locked = s.locked; switchedOut = !s.onConsole }
    }

    /// Событие macOS. Пачка событий дает одну проверку сразу и одну после того, как переход закончится.
    func changed(space: Bool = false) {
        if displaysAsleep || sessionAway { healFlags() }
        if displaysAsleep || sessionAway || settling { return }
        if !soon {
            soon = true
            DispatchQueue.main.async { [weak self] in self?.soon = false; self?.garland?.checkVisibility() }
        }
        settle?.cancel()
        settle = check(after: 0.8)
        // переход в полный экран анимируется: через две секунды строка меню уже точно убрана
        if space { late?.cancel(); late = check(after: 2) }
    }

    private func check(after t: Double) -> DispatchWorkItem {
        let w = DispatchWorkItem { [weak self] in self?.garland?.checkVisibility() }
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
        return w
    }

    private func dockMayChange() {
        dock?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, !self.displaysAsleep, !self.sessionAway else { return }
            self.garland?.rebuildIfDockChanged()
        }
        dock = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }

    // MARK: что работает, пока гирлянда видна

    private func tick() {
        garland?.checkDisplays()
        if decision.pollWindows { garland?.checkVisibility(trigger: .poll) }
        if decision.pollTyping { garland?.checkTyping() }
    }

    /// Включает ровно то, что нужно сейчас. Спрятанная гирлянда не держит ни опроса, ни слежения за указателем, ни таймера огней.
    fileprivate func apply(_ d: VisibilityDecision) {
        decision = d
        if d.animate, pollTimer == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.5
            RunLoop.main.add(t, forMode: .default)
            pollTimer = t
        } else if !d.animate, let t = pollTimer {
            t.invalidate()
            pollTimer = nil
        }

        // Полупрозрачность под указателем: движение мыши только читаем, щелчки не перехватываем
        if d.animate, pointer.isEmpty {
            let moved: () -> Void = { [weak self] in self?.garland?.mouseMoved(NSEvent.mouseLocation) }
            pointer = [NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in moved() },
                       NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { e in moved(); return e }].compactMap { $0 }
        } else if !d.animate, !pointer.isEmpty {
            pointer.forEach(NSEvent.removeMonitor)
            pointer = []
        }

        if d.recheckOnClick, clicks == nil {
            clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
                guard let self, Date().timeIntervalSince(self.lastClickCheck) > 3 else { return }
                self.lastClickCheck = Date()
                self.changed()
            }
        } else if !d.recheckOnClick, let c = clicks {
            NSEvent.removeMonitor(c)
            clicks = nil
        }

        if d.animate {
            pause?.cancel()
            pause = nil
            if LightDriver.shared.paused { LightDriver.shared.paused = false; LightDriver.shared.tick() }
        } else if d.reason == .away {
            LightDriver.shared.paused = true
        } else if !LightDriver.shared.paused, pause == nil {
            // огни останавливаем после волны гашения; новые события этот срок не отодвигают
            let w = DispatchWorkItem { [weak self] in self?.pause = nil; LightDriver.shared.paused = true }
            pause = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: w)
        }
    }

    // MARK: окна

    /// Один запрос списка окон на проверку: из него и полный экран, и развернутое окно под строкой меню.
    fileprivate func readWindows() -> (windows: [FullScreen.Window], desktops: [CGRect]) {
        windowQueries += 1
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let h = DisplayInfo.mainHeight
        return (FullScreen.windows(from: list, mainHeight: h), FullScreen.desktops(from: list, mainHeight: h))
    }

    fileprivate func updateCoverage(displays: [DisplayInfo], windows: [FullScreen.Window], desktops: [CGRect], frontPID: pid_t?,
                                    trigger: Visibility.Trigger) {
        var gone = Set<String>()
        for d in displays {
            let center = CGPoint(x: d.frame.midX, y: d.frame.midY)
            if desktops.contains(where: { $0.contains(center) }) { desktopSeen.insert(d.id) } else if desktopSeen.contains(d.id) { gone.insert(d.id) }
        }
        let o = NSApplication.shared.currentSystemPresentationOptions
        let context = FullScreen.Context(
            separateSpaces: NSScreen.screensHaveSeparateSpaces,
            menuBarAutoHides: UserDefaults.standard.bool(forKey: "_HIHideMenuBar"),
            menuBarInFullScreen: UserDefaults.standard.bool(forKey: "AppleMenuBarVisibleInFullscreen"),
            frontHidesUI: !o.isDisjoint(with: [.hideMenuBar, .autoHideMenuBar, .hideDock]),
            frontFullScreen: o.contains(.fullScreen))
        let c = FullScreen.coverage(
            screens: displays.map { .init(frame: $0.frame, safeTop: $0.safeTop, isMain: $0.isMain, desktopGone: gone.contains($0.id)) },
            windows: windows, frontPID: frontPID, ownPID: ProcessInfo.processInfo.processIdentifier, context: context,
            isRegular: { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular })
        accept(.init(native: Set(c.native.map { displays[$0].id }), borderless: Set(c.borderless.map { displays[$0].id })),
               present: Set(displays.map(\.id)), trigger: trigger)
    }

    /// Перемену, которую увидел опрос, подтверждаем через 0,3 с: иначе гирлянда мигнула бы посреди перехода.
    func accept(_ found: Visibility.Covered, present: Set<String>, trigger: Visibility.Trigger) {
        let old = Visibility.Covered(native: covered.native.intersection(present), borderless: covered.borderless.intersection(present))
        let new = Visibility.merge(old: old, new: found, trigger: trigger)
        if trigger == .poll && old.all != new.all && unconfirmed != new {
            unconfirmed = new
            covered = old
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                if self?.unconfirmed != nil { self?.garland?.checkVisibility(trigger: .poll) }
            }
            return
        }
        unconfirmed = nil
        covered = new
    }
}

// MARK: - Применение

extension GarlandController {
    /// Подписки, от которых зависит видимость. Вызывается один раз из init.
    func observeWorkspace() { watch.start(self) }

    var displaysAsleep: Bool { watch.displaysAsleep }
    var mouseMonitor: Any? { watch.pointer.first }
    /// Гирлянда сейчас видна хотя бы на одном экране.
    var isShowing: Bool { screens.contains { !$0.suppressed } }

    static let callApps: Set<String> = ["us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.FaceTime",
                                        "com.cisco.webexmeetingsapp"]

    /// После пересборки: верх гирлянды над развернутым окном сразу стоит на своем месте.
    func checkTopWindow() { checkVisibility(trigger: .poll) }

    /// Видимость: выключатель, «спрятать на время», полноэкранная программа на этом экране, звонок, сон и блокировка.
    func checkVisibility(force: Bool = false, trigger: Visibility.Trigger = .event) {
        let front = NSWorkspace.shared.frontmostApplication, own = ProcessInfo.processInfo.processIdentifier
        // Проверено: Zoom держит большое окно на экране и вне звонка, а камера включена постоянно,
        // поэтому надежно определяется только «программа для звонков впереди». Подпись галочки говорит именно это.
        var input = VisibilityInput(
            displays: screens.map(\.display), enabled: settings.enabled, hiddenUntil: settings.hiddenUntil,
            autoHideFullScreen: settings.autoHideFullScreen,
            callInFront: settings.hideOnCalls && GarlandController.callApps.contains(front?.bundleIdentifier ?? ""),
            displaysAsleep: watch.displaysAsleep, sessionAway: watch.sessionAway,
            topEdge: settings.effectiveEdges.top, watchesTyping: settings.calmWhileTyping)
        let hidden = Visibility.globalReason(input)
        // Возврат после сна еще идет: гирлянду покажет cameBack, когда экраны улягутся
        if watch.settling && hidden == nil { return }
        if !screens.isEmpty, hidden == nil, settings.autoHideFullScreen || input.topEdge {
            let (windows, desktops) = watch.readWindows()
            if settings.autoHideFullScreen {
                // Смотрим все мониторы: при общем Space ответ зависит от главного, даже если гирлянды на нем нет
                watch.updateCoverage(displays: displays, windows: windows, desktops: desktops, frontPID: front?.processIdentifier, trigger: trigger)
            }
            let up = input.topEdge ? FullScreen.toppedOut(displays: input.displays, windows: windows, frontPID: front?.processIdentifier, ownPID: own) : []
            for s in screens { s.slideTop(up: up.contains(s.display.id)) }
        }
        input.native = watch.covered.native
        input.borderless = watch.covered.borderless
        show(Visibility.decide(input), force: force)
    }

    private func show(_ d: VisibilityDecision, force: Bool) {
        let wave = GarlandController.viaSwitch
        GarlandController.viaSwitch = false
        let live = Set(screens.map(ObjectIdentifier.init))
        watch.faded.formIntersection(live)
        watch.turns = watch.turns.filter { live.contains($0.key) }
        var returned = false
        for s in screens {
            s.panels.forEach { $0.setFullScreenAllowed(!settings.autoHideFullScreen) }
            let want = d.visible.contains(s.display.id)
            guard force || want == s.suppressed else { continue }
            let wasHidden = s.suppressed, key = ObjectIdentifier(s)
            s.suppressed = !want
            let turn = (watch.turns[key] ?? 0) + 1
            watch.turns[key] = turn
            if want {
                returned = true
                let relight = wave && wasHidden
                s.setVisible(true, animated: !relight, duration: 0.25)
                // Выключатель в окне зажигает огни волной по периметру. После гашения волной их надо зажечь заново в любом случае:
                // если вернуть гирлянду клавишами, хвоя появлялась, а огни оставались темными.
                if relight || watch.faded.contains(key) {
                    Blink.apply(key: s, mode: shownMode, speed: settings.speed, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: eco,
                                reduceMotion: reduceMotion, ignite: relight)
                }
                watch.faded.remove(key)
            } else if wave && !wasHidden && d.reason == .off {
                // выключатель в окне: огни гаснут волной, затем гирлянда уходит
                LightDriver.shared.fadeOut(key: s)
                watch.faded.insert(key)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self, weak s] in
                    guard let self, let s, s.suppressed, self.watch.turns[ObjectIdentifier(s)] == turn else { return }
                    s.setVisible(false, animated: true, duration: 0.2)
                }
            } else {
                s.setVisible(false, animated: d.reason != .away, duration: 0.25)      // ⌃⌥⌘G, меню, автоскрытие: быстро
            }
        }
        watch.apply(d)
        if returned { refreshHover() }

        let text: String?
        switch d.reason {
        case .until(let u)?: reason = .until(u); text = "\(L("Спрятана до")) \(u.formatted(date: .omitted, time: .shortened))"
        case .call?: reason = .call; text = L("Спрятана: впереди программа для звонков")
        case .fullScreen?: reason = .fullScreen; text = L("Спрятана: полноэкранное приложение")
        case .off?, .away?, nil: reason = nil; text = nil
        }
        if GarlandStatus.shared.reasonText != text { GarlandStatus.shared.reasonText = text }
        let on = settings.enabled && reason == nil
        if GarlandStatus.shared.visible != on { GarlandStatus.shared.visible = on }
        onStateChange?()
    }

    // MARK: «Тише, пока печатаю» — без разрешений: время с последнего нажатия клавиши
    func checkTyping() {
        guard settings.calmWhileTyping else { if settings.typingNow { settings.typingNow = false }; return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if idle < 1.5 {
            if watch.typingSince == nil { watch.typingSince = Date() }
            if !settings.typingNow, Date().timeIntervalSince(watch.typingSince!) >= 3 { settings.typingNow = true }
        } else if idle >= 10 {
            watch.typingSince = nil
            if settings.typingNow { settings.typingNow = false }
        } else if !settings.typingNow {
            watch.typingSince = nil
        }
    }
}
