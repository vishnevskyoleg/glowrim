import AppKit
import Combine

/// Связывает настройки, экраны и анимации.
final class GarlandController {
    let assets = Assets()
    let settings: Settings
    var screens: [ScreenGarland] = []
    private var bag = Set<AnyCancellable>()
    private var builtKey = ""
    private var incomplete = false      // собрать не вышло: картинок не было на месте
    var appliedKey = ""
    var powerSource: CFRunLoopSource?
    var eco = false
    private var ignitePending = true
    private var hiddenTimer: Timer?
    var onBatteryLow: (() -> Void)?
    /// Видимость: сон, блокировка, опрос окон, слежение за указателем (Visibility.swift).
    let watch = VisibilityWatch()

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

    /// Режим, который реально показывается, с учетом предпросмотра. «Случайно» из старых настроек заменяется при чтении.
    var shownMode: BlinkMode { settings.effectiveMode }

    init(settings: Settings) {
        self.settings = settings
        settings.changed
            .receive(on: DispatchQueue.main)      // RunLoop.main молчит, пока открыто меню или тянут ползунок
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
        hiddenTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.incomplete, self.screenWork == nil { self.rebuild() }
            if let u = self.settings.hiddenUntil, u <= Date() { self.settings.hiddenUntil = nil }
            if let c = self.settings.calmUntil, c <= Date() { self.settings.calmUntil = nil }   // «спокойный час» закончился
        }
    }

    // MARK: наведение указателя

    private var unhoverWork: [ObjectIdentifier: DispatchWorkItem] = [:]

    /// Полупрозрачен только участок ~300 pt около указателя; возвращается через 0,6 с после ухода.
    private static let noHover = UserDefaults.standard.bool(forKey: "testNoHover")   // кадры для пресс-кита

    func mouseMoved(_ p: NSPoint) {
        if Self.noHover { return }
        for s in screens where !s.suppressed {
            for (panel, mask) in s.hoverMasks {
                let id = ObjectIdentifier(panel)
                // у углового окна две полосы: указатель ушел, только если его нет ни в одной
                if s.hoverRects.contains(where: { $0.0 === panel && $0.1.contains(p) }) {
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

    /// Мышь сдвинули или гирлянда вернулась: пока она была спрятана, движения не читались, и прозрачное место могло остаться там,
    /// где указателя уже нет.
    func refreshHover() { mouseMoved(pointerLocation()) }
    var pointerLocation: () -> NSPoint = { NSEvent.mouseLocation }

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
    /// Монитор на месте и показывает свою картинку, даже если его сейчас нет в списке экранов.
    var isConnected: (UInt32) -> Bool = { GarlandController.isOnline($0) }
    /// Показ пересобранного экрана на месте прежнего.
    var present: (ScreenGarland) -> Void = { $0.setVisible(true, animated: false) }

    /// Подключенные экраны: гирлянда горит на каждом.
    var displays: [DisplayInfo] { slots.map(\.display) }
    /// Что построено, в том же порядке, что screens.
    private(set) var slots: [DisplaySlot] = []
    private var screenWork: DispatchWorkItem?
    private var burst = EventBurst()
    private var seenFingerprint: [CGRect] = []

    /// Подключили, отключили или подвинули монитор, сменили разрешение, Dock переехал.
    func screensChanged() {
        // Окна исчезнувшего монитора macOS переносит на оставшийся: убираем их сразу, не дожидаясь конца пачки событий
        // Живой монитор из списка на миг пропадает: пока подключается второй, у обоих бывают одни координаты. Его окна не трогаем,
        // иначе гирлянда на нем мигнет. Что с ним стало на самом деле, решит пересборка.
        let listed = Set(readDisplays().map(\.id))
        let here = listed.union(slots.filter { !listed.contains($0.id) && isConnected($0.display.displayID) }.map(\.id))
        trace("событие, в списке \(listed.count) из \(slots.count) построенных, убираем \(slots.count - slots.filter { here.contains($0.id) }.count)")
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
    func checkDisplays() {
        guard screenWork == nil, screens.contains(where: { !$0.suppressed }), fingerprint() != seenFingerprint else { return }
        screensChanged()
    }

    /// Запустили или закрыли программу: Dock мог стать шире. Экраны с прежней раскладкой не трогаем.
    func rebuildIfDockChanged() { rebuild() }

    /// Значок Glowrim в Dock включили или убрали насовсем: Dock стал другой длины, а macOS об этом не сообщает.
    func ownDockIcon(stays: Bool) {
        guard DockContents.ownIconStays != stays else { return }
        DockContents.ownIconStays = stays
        watch.dockMayChange()
    }

    /// Только по списку macOS: CGDisplayIsOnline для отключенного монитора возвращает -1, а для номера 0 говорит «подключен».
    nonisolated static func isOnline(_ id: UInt32) -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32), n: UInt32 = 0
        guard CGGetOnlineDisplayList(32, &ids, &n) == .success else { return false }
        return ids.prefix(Int(n)).contains(id) && CGDisplayMirrorsDisplay(id) == 0
    }

    /// Журнал пересборок для проверок: ключ запуска -testDebug YES.
    private func trace(_ s: @autoclosure () -> String) {
        guard UserDefaults.standard.bool(forKey: "testDebug") else { return }
        FileHandle.standardError.write(Data("экраны \(String(format: "%.2f", ProcessInfo.processInfo.systemUptime)): \(s())\n".utf8))
    }

    private func retire(_ s: ScreenGarland) {
        LightDriver.shared.remove(key: s)
        for p in s.panels { unhoverWork.removeValue(forKey: ObjectIdentifier(p))?.cancel() }
        s.close()
    }

    // MARK: построение и применение

    /// Приводит окна к текущим экранам и настройкам. Экраны, где ничего не изменилось, не трогает.
    /// Картинок нет на месте: прежние окна остаются, новые соберутся, когда файлы вернутся.
    func rebuild() {
        screenWork?.cancel()
        screenWork = nil
        burst.reset()
        seenFingerprint = fingerprint()

        let dock = readDock()
        let pieces = assets.pieces(for: settings.effectiveModel)
        let next = DisplayPlan.slots(all: readDisplays(), metrics: pieces.metrics,
                                     edges: settings.effectiveEdges, thickness: settings.thickness,
                                     dock: { DockInfo.make(display: $0, contents: dock) })
        let plan = DisplayPlan.diff(old: slots, new: next, contentChanged: buildKey != builtKey)
        if !(plan.add.isEmpty && plan.rebuild.isEmpty), !pieces.filesExist {
            trace("картинок нет на месте, оставляем прежние окна")
            let pairs = Array(zip(slots, screens)), gone = Set(plan.remove)
            for (slot, s) in pairs where gone.contains(slot.id) { retire(s) }
            slots = pairs.filter { !gone.contains($0.0.id) }.map(\.0)
            screens = pairs.filter { !gone.contains($0.0.id) }.map(\.1)
            incomplete = true      // повторит следующая перемена настроек или hiddenTimer
            apply(force: false)
            return
        }
        incomplete = false
        builtKey = buildKey
        if !plan.isEmpty {
            trace("пересборка: оставлены \(plan.keep.count), новые \(plan.add.count), убраны \(plan.remove.count), заново \(plan.rebuild.count)")
            for n in next where plan.rebuild.contains(n.id) { if let o = slots.first(where: { $0.id == n.id }) { trace("  было \(o.summary)\n  стало \(n.summary)") } }
        }

        let old = Dictionary(uniqueKeysWithValues: zip(slots.map(\.id), screens))
        let keep = Set(plan.keep)
        var fresh: [ScreenGarland] = []
        screens = next.map { slot in
            if keep.contains(slot.id), let s = old[slot.id] { return s }
            let s = ScreenGarland(display: slot.display, dock: slot.dock, pieces: pieces, settings: settings, lightBackdrop: lightBackdrop,
                                  hostsSign: true, seed: slot.display.seed)
            // Пересборка без гашения: новые окна встают на место видимых. Спрятанный экран (фильм, презентация) остается спрятанным.
            if let was = old[slot.id] {
                if !was.suppressed { s.suppressed = false }
                s.slideTop(up: was.topUp, animated: false)
            }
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
            for s in fresh where s.suppressed { LightDriver.shared.hide(key: s) }      // пока экран спрятан, его огни не считаются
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

    private var buildKey: String { "\(settings.effectiveModel)|\(settings.thickness.rawValue)|\(settings.effectiveEdges.rawValue)|\(lightBackdrop)|\(settings.sign.rawValue)|\(settings.notchLights)" }
    private var applyKey: String { "\(shownMode.rawValue)|\(settings.speed.rawValue)|\(eco)|\(reduceMotion)" }
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func sync(force: Bool = false) {
        if incomplete || buildKey != builtKey { rebuild() } else { apply(force: force) }
    }

    private func apply(force: Bool) {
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

    /// Почему гирлянда сейчас не видна (для выключателя в окне).
    enum HiddenReason { case until(Date), call, fullScreen }
    var reason: HiddenReason?
    var onStateChange: (() -> Void)?
    /// Изменение пришло от выключателя в окне — тогда гашение и зажигание волной; иначе быстро (0,25 с).
    static var viaSwitch = false

    var unitCount: Int { screens.reduce(0) { $0 + $1.units.count } }
    var glowBucketCount: Int { screens.reduce(0) { $0 + $1.glowBuckets.count } }
}
