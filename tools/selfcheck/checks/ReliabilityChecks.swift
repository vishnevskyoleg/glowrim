import AppKit

/// Надежность: то, что ломается не сразу, а при работе с программой. Окна не показываются.
@MainActor func reliabilityChecks() {
    Check.group("Надежность")
    let probe = GarlandPanel.probe
    GarlandPanel.probe = { _, _ in }
    defer { GarlandPanel.probe = probe }
    trackingChecks()
    cornerHoverChecks()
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

/// Угловое окно ловит указатель двумя полосами. Указатель стоит в одной из них: прозрачность держится.
@MainActor private func cornerHoverChecks() {
    let g = stand(Fake.display("A", 1000, 640, scale: 1, main: true)), s = g.screens[0]
    let twice = s.panels.filter { p in s.hoverRects.filter { $0.0 === p }.count == 2 }
    Check.equal("у четырех углов по две полосы", twice.count, 4)
    s.suppressed = false
    for p in twice.prefix(1) {
        let arms = s.hoverRects.filter { $0.0 === p }.map(\.1)
        for (n, arm) in arms.enumerated() {
            let other = arms[1 - n]
            // точка в этой полосе, но не в соседней
            let at = [CGPoint(x: arm.minX + 3, y: arm.minY + 3), CGPoint(x: arm.maxX - 3, y: arm.maxY - 3)].first { !other.contains($0) }
            guard let at, let mask = s.hoverMasks[p] else { Check.ok("точка в полосе угла есть", false); continue }
            g.mouseMoved(at)
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            Check.ok("указатель стоит на углу, полоса \(n + 1): угол прозрачный", mask.active)
            g.mouseMoved(CGPoint(x: 500, y: 320))
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            Check.ok("указатель ушел с угла, полоса \(n + 1): угол снова плотный", !mask.active)
        }
    }
    // гирлянду спрятали под указателем, вернули, когда он уже в другом месте и не двигается
    if let p = twice.first, let arm = s.hoverRects.first(where: { $0.0 === p })?.1, let mask = s.hoverMasks[p] {
        g.mouseMoved(CGPoint(x: arm.midX, y: arm.midY))
        s.suppressed = true
        g.pointerLocation = { CGPoint(x: 500, y: 320) }
        g.settings.autoHideFullScreen = false; g.settings.edges = .all; g.settings.hideOnCalls = false; g.settings.enabled = true
        g.sync()
        let end = Date().addingTimeInterval(3)
        while Date() < end, mask.active { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        Check.ok("гирлянда вернулась, указателя рядом нет: прозрачного места не осталось", !s.suppressed && !mask.active)
        g.settings.enabled = false; g.settings.autoHideFullScreen = true; g.settings.hideOnCalls = true; g.sync()
    }
    g.readDisplays = { [] }; g.rebuild()
}
