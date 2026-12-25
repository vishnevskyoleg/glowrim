import AppKit

/// Живой контроллер с настоящими уведомлениями macOS. Окна не показываются: GarlandPanel.probe только считает показы.
@MainActor func visibilityWatchChecks() {
    func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    /// Ждет события, а не времени: быстрее обычной паузы и не зависит от загрузки Mac.
    func until(_ limit: Double = 5, _ done: () -> Bool) { let end = Date().addingTimeInterval(limit); while !done() && Date() < end { wait(0.02) } }
    var shown = 0
    GarlandPanel.probe = { _, on in if on { shown += 1 } }
    defer { GarlandPanel.probe = nil }

    let settings = Settings()
    settings.enabled = true; settings.hiddenUntil = nil; settings.hideOnCalls = false; settings.autoHideFullScreen = false
    settings.calmWhileTyping = false; settings.mode = .steady; settings.brightness = 1
    let g = GarlandController(settings: settings)
    g.watch.locked = false; g.watch.switchedOut = false       // проверка идет и при заблокированном Mac
    g.rebuild()
    until { LightDriver.shared.isTicking }
    guard !g.screens.isEmpty else { print("  экранов нет, контроллер не проверен"); return }
    let panels = g.screens.reduce(0) { $0 + $1.panels.count }
    Check.equal("запуск: каждое окно показано один раз", shown, panels)
    Check.ok("видна: опрос и указатель работают", g.watch.pollTimer != nil && g.mouseMonitor != nil && LightDriver.shared.isTicking)

    let wnc = NSWorkspace.shared.notificationCenter
    func post(_ n: Notification.Name) { wnc.post(name: n, object: nil) }
    func quiet() -> Bool { g.watch.pollTimer == nil && g.mouseMonitor == nil && !LightDriver.shared.isTicking && !g.isShowing }
    func dimmest() -> Float { g.screens[0].units.map(\.ember.opacity).min() ?? 0 }

    // сон экрана → экран блокировки → вход
    shown = 0
    post(NSWorkspace.screensDidSleepNotification)
    Check.ok("сон экрана: ни опроса, ни огней, ни слежения за указателем", quiet())
    let q = g.watch.windowQueries
    for _ in 0..<5 { post(NSWorkspace.didActivateApplicationNotification) }
    wait(0.9)
    Check.equal("сон экрана: список окон не спрашивали", g.watch.windowQueries, q)
    g.watch.locked = true
    post(NSWorkspace.screensDidWakeNotification)
    wait(0.7)
    Check.ok("экран проснулся заблокированным: гирлянды нет", quiet() && shown == 0)
    g.watch.locked = false
    post(NSWorkspace.sessionDidBecomeActiveNotification)
    post(NSWorkspace.activeSpaceDidChangeNotification)
    post(NSWorkspace.didActivateApplicationNotification)
    wait(0.3)
    Check.equal("возврат: ждем, пока экраны улягутся", shown, 0)
    wait(2.7)       // все отложенные проверки после возврата, последняя через 2 с
    Check.equal("возврат: каждое окно показано один раз", shown, panels)
    Check.ok("возврат: окна на своих местах", g.screens.allSatisfy { s in
        s.panels.allSatisfy { s.display.frame.insetBy(dx: -200, dy: -200).contains($0.frame) }
    })

    // другой пользователь
    post(NSWorkspace.sessionDidResignActiveNotification)
    Check.ok("другой пользователь: все остановлено", quiet())
    post(NSWorkspace.sessionDidBecomeActiveNotification)
    until { g.isShowing }
    Check.ok("вернулись: горит", g.isShowing && LightDriver.shared.isTicking)

    // пачка событий
    let before = g.watch.windowQueries
    for _ in 0..<10 { post(NSWorkspace.didActivateApplicationNotification) }
    wait(0.9)
    let asked = g.watch.windowQueries - before
    Check.ok("десять событий подряд: не больше четырех запросов списка окон, было \(asked)", asked <= 4)

    // пауза вручную
    settings.hiddenUntil = Date().addingTimeInterval(3600)
    wait(2)
    Check.ok("пауза: через две секунды все остановлено", quiet())
    let paused = g.watch.windowQueries
    wait(1)
    Check.equal("пауза: список окон не спрашиваем", g.watch.windowQueries, paused)
    settings.hiddenUntil = nil
    until { g.isShowing }
    Check.ok("пауза снята: горит", g.isShowing && LightDriver.shared.isTicking)

    // выключили в окне (волна), включили клавишами: огни не остаются темными
    GarlandController.viaSwitch = true
    settings.enabled = false
    wait(1.7)
    Check.ok("выключатель: огни погасли", (g.screens[0].units.map(\.ember.opacity).max() ?? 1) < 0.05)
    wait(0.4)
    settings.enabled = true
    until { g.isShowing && dimmest() > 0.3 }
    Check.ok("включили клавишами: огни горят, самый тусклый \(dimmest())", dimmest() > 0.3)

    // выключили и сразу включили
    GarlandController.viaSwitch = true
    settings.enabled = false
    wait(0.5)
    settings.enabled = true
    wait(1.4)       // за это время сработало бы устаревшее скрытие
    Check.ok("выключили и сразу включили: горит", g.isShowing && LightDriver.shared.isTicking && dimmest() > 0.3)

    // пересборка не показывает гирлянду там, где она спрятана
    settings.enabled = false
    until { !g.isShowing }
    shown = 0
    settings.thickness = settings.thickness == .thin ? .medium : .thin
    wait(0.4)
    Check.equal("пересборка спрятанной гирлянды: ни одной вспышки", shown, 0)

    // перемену из опроса подтверждаем
    let ids = Set(DisplayInfo.current().map(\.id))
    let game = Visibility.Covered(borderless: ids)
    g.watch.accept(.init(), present: ids, trigger: .event)
    g.watch.accept(game, present: ids, trigger: .poll)
    Check.equal("опрос увидел игру впервые: ждем", g.watch.covered, .init())
    g.watch.accept(game, present: ids, trigger: .poll)
    Check.equal("подтвердилось: прячем", g.watch.covered, game)
    g.watch.accept(.init(), present: [], trigger: .event)
    Check.equal("монитор отключили: забыли", g.watch.covered, .init())

    Check.ok("автоскрытие включено: в чужой полный экран окно не просится", !GarlandPanel.behavior(fullScreen: false).contains(.fullScreenAuxiliary))
    g.screens.forEach { LightDriver.shared.remove(key: $0); $0.close() }
    g.screens = []
    g.checkVisibility()
}
