import AppKit

/// Надежность: то, что ломается не сразу, а при работе с программой. Окна не показываются.
@MainActor func reliabilityChecks() {
    Check.group("Надежность")
    let probe = GarlandPanel.probe
    GarlandPanel.probe = { _, _ in }
    defer { GarlandPanel.probe = probe }
    trackingChecks()
}

@MainActor private func stand(_ d: DisplayInfo) -> GarlandController {
    let s = Settings()
    s.enabled = false; s.hiddenUntil = nil; s.previewModel = nil; s.previewMode = nil; s.calmUntil = nil
    s.model = "spruce"; s.edges = .all; s.thickness = .thin; s.backdrop = .dark; s.brightness = 0.85; s.sign = .none; s.notchLights = false
    let g = GarlandController(settings: s)
    g.readDisplays = { [d] }
    g.readDock = { DockContents(tile: 48, icons: 5, separators: 1) }
    g.fingerprint = { [] }
    g.present = { _ in }
    g.rebuild()
    return g
}

/// Пока держат ползунок или открыто меню, главный цикл macOS работает в режиме слежения за мышью.
@MainActor private func trackingChecks() {
    let g = stand(Fake.display("A", 1000, 640, scale: 1, main: true))
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    g.settings.brightness = 0.4
    let end = Date().addingTimeInterval(1)
    // таймер нужен, чтобы цикл в этом режиме не вышел сразу
    let keep = Timer(timeInterval: 0.02, repeats: true) { _ in }
    RunLoop.main.add(keep, forMode: .eventTracking)
    while Date() < end, g.screens[0].lightHolders.contains(where: { abs($0.opacity - 0.4) > 0.001 }) {
        RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.05))
    }
    keep.invalidate()
    Check.ok("ползунок еще держат: яркость уже новая", g.screens[0].lightHolders.allSatisfy { abs($0.opacity - 0.4) < 0.001 })
    g.readDisplays = { [] }; g.rebuild()
}
