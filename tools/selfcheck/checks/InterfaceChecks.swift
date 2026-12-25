import AppKit

// Живое поведение меню и окон: открытое меню, ползунок, свернутое и закрытое окно. На экран ничего не выводится.
@MainActor func interfaceChecks() {
    trackingChecks()
    openWindowChecks()
    batteryHintChecks()
}

private func pause(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }

/// Пока открыто меню или тянут ползунок, цикл событий идет в режиме eventTracking: гирлянда обязана меняться и в нем.
@MainActor private func trackingChecks() {
    func track(_ t: Double) {
        let end = Date().addingTimeInterval(t)
        while Date() < end { RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.02)) }
    }
    withSuite { suite in
        let s = Settings(suite: suite), g = GarlandController(settings: s)
        g.readDisplays = { [Fake.display("A", 1000, 640, scale: 1, main: true)] }
        g.readDock = { DockContents(tile: 48, icons: 5, separators: 1) }
        g.fingerprint = { [] }
        g.present = { _ in }
        g.rebuild()
        pause(0.1)
        s.brightness = 0.4
        track(0.3)
        Check.ok("ползунок еще держат: яркость на экране уже новая", g.screens.first?.lightHolders.first.map { abs($0.opacity - 0.4) < 0.01 } == true)
        s.hiddenUntil = Date().addingTimeInterval(600)
        track(0.3)
        Check.ok("меню открыто: причина «спрятана до» видна сразу", GarlandStatus.shared.reasonText?.hasPrefix(L("Спрятана до")) == true)
        s.enabled = false
        pause(0.2)
        g.readDisplays = { [] }
        g.rebuild()
        GarlandStatus.shared.reasonText = nil; GarlandStatus.shared.visible = true
    }
    withSuite { suite in
        let s = Settings(suite: suite), mb = MenuBuilder(settings: s, models: Assets().models) {}, menu = mb.quickMenu(includeQuit: true)
        let row = menu.items[0].view as! StatusRowView, action = menu.items.first { $0.action == #selector(MenuBuilder.toggleEnabled) }!
        Check.equal("меню: гирлянда горит", action.title, L("Спрятать гирлянду"))
        row.onToggle?(false); track(0.2)
        Check.equal("меню: после выключателя пункт говорит, что сделает", action.title, L("Показать гирлянду"))
        row.onToggle?(true); track(0.2)
        Check.equal("меню: и обратно", action.title, L("Спрятать гирлянду"))
    }
}

/// Окно, которое только говорит, что оно открыто или свернуто.
private final class PretendWindow: NSWindow {
    var shown = false, mini = false
    override var isVisible: Bool { shown }
    override var isMiniaturized: Bool { mini }
}
private final class QuietApp: AppDelegate {
    var log: [String] = []
    override func showSettings(on screen: NSScreen? = nil) { log.append("настройки") }
    override func present(_ w: NSWindow) { log.append(w === welcomeWindow ? "приветствие" : "другое окно") }
}

@MainActor private func openWindowChecks() {
    func window() -> PretendWindow {
        let w = PretendWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        return w
    }
    let app = QuietApp(), settings = window(), welcome = window()
    app.settingsWindow = settings; app.welcomeWindow = welcome
    Check.ok("окна закрыты: значок в Dock не нужен", !app.hasOpenWindow)
    welcome.shown = true
    Check.ok("открыто приветствие: значок в Dock остается", app.hasOpenWindow)
    welcome.shown = false; settings.mini = true
    Check.ok("настройки свернуты: значок в Dock остается", app.hasOpenWindow)

    _ = app.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: true)
    app.welcomeWindow = nil
    _ = app.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: true)
    Check.equal("щелчок по значку в Dock: приветствие, а без него настройки", app.log, ["приветствие", "настройки"])

    // Указатель остался над плиткой, а окно свернули или ушли в другую программу: ухода указателя не будет.
    let ways: [(String, () -> Void)] = [
        ("окно свернули", { app.windowDidMiniaturize(Notification(name: NSWindow.didMiniaturizeNotification, object: settings)) }),
        ("ушли в другую программу", { app.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification)) })]
    for (name, leave) in ways {
        app.hover.hover(.model("cedar"), inside: true, selected: false)
        pause(0.3)
        Check.equal("\(name): до этого предпросмотр виден", app.settings.previewModel, "cedar")
        leave()
        Check.ok("\(name): предпросмотр снят", app.settings.previewModel == nil)
    }
}

@MainActor private func batteryHintChecks() {
    withSuite { suite in
        let s = Settings(suite: suite)
        s.mode = .festive
        Check.ok("батарея садится: предлагаем спокойный режим", AppDelegate.canBeCalmer(s))
        s.calmUntil = Date().addingTimeInterval(600)
        Check.ok("«Потише на час» уже включено: не предлагаем", !AppDelegate.canBeCalmer(s))
        s.calmUntil = Date().addingTimeInterval(-1)
        Check.ok("час прошел: снова предлагаем", AppDelegate.canBeCalmer(s))
        s.mode = .steady
        Check.ok("ровный свет: не предлагаем", !AppDelegate.canBeCalmer(s))
    }
}

/// Закрытое окно настроек остается в памяти: схемы режимов в нем не должны мигать впустую.
@MainActor func schemeChecks(_ app: AppDelegate, _ w: NSWindow) {
    func frame() -> Data? {
        guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep.tiffRepresentation
    }
    func changes() -> Bool {
        pause(0.4)
        let first = frame()
        for _ in 0..<4 { pause(0.3); if frame() != first { return true } }
        return false
    }
    if !app.garland.reduceMotion { Check.ok("окно открыто: схемы режимов мигают", changes()) }
    app.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: w))
    Check.ok("окно закрыто: схемы режимов стоят", !changes())
}
