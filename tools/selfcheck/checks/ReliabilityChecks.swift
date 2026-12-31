import AppKit

/// Надежность: то, что ломается не сразу, а при работе с программой. Окна не показываются.
@MainActor func reliabilityChecks() {
    Check.group("Надежность")
    let probe = GarlandPanel.probe
    GarlandPanel.probe = { _, _ in }
    defer { GarlandPanel.probe = probe }
    trackingChecks()
    cornerHoverChecks()
    movedAppChecks()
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
    waitDelivered(0.1)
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
    // При смене параметров экрана контроллер заново читает настройки видимости.
    g.settings.autoHideFullScreen = false; g.settings.hideOnCalls = false; g.settings.enabled = true
    g.sync()
    Check.ok("гирлянда включена, угол виден", !s.suppressed)
    for p in twice.prefix(1) {
        let arms = s.hoverRects.filter { $0.0 === p }.map(\.1)
        for (n, arm) in arms.enumerated() {
            let other = arms[1 - n]
            // точка в этой полосе, но не в соседней
            let at = [CGPoint(x: arm.minX + 3, y: arm.minY + 3), CGPoint(x: arm.maxX - 3, y: arm.maxY - 3)].first { !other.contains($0) }
            guard let at, let mask = s.hoverMasks[p] else { Check.ok("точка в полосе угла есть", false); continue }
            // место указателя задаем сами: иначе настоящая мышь за эти доли секунды уведет его с угла
            g.pointerLocation = { at }
            g.refreshHover()
            if n == 1 {
                NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
            }
            waitDelivered(0.1)
            g.refreshHover()
            waitDelivered(0.7)
            Check.ok("полоса \(n + 1): экран остался видимым", !s.suppressed && g.screens.first === s)
            Check.ok("указатель стоит на углу, полоса \(n + 1): угол прозрачный", mask.active)
            g.pointerLocation = { CGPoint(x: 500, y: 320) }
            g.refreshHover()
            waitDelivered(0.8)
            Check.ok("указатель ушел с угла, полоса \(n + 1): угол снова плотный", !mask.active)
        }
    }
    // гирлянду спрятали под указателем, вернули, когда он уже в другом месте и не двигается
    if let p = twice.first, let arm = s.hoverRects.first(where: { $0.0 === p })?.1, let mask = s.hoverMasks[p] {
        for notify in [false, true] {
            g.pointerLocation = { CGPoint(x: arm.midX, y: arm.midY) }
            g.refreshHover()
            Check.ok("до выключения угол прозрачный", mask.active)
            g.settings.enabled = false
            g.sync()
            if notify {
                NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
            }
            g.pointerLocation = { CGPoint(x: 500, y: 320) }
            g.refreshHover()
            waitDelivered(0.8)
            Check.ok("выключенная гирлянда пропускает движение мыши", s.suppressed && mask.active)
            g.settings.enabled = true
            g.sync()
            let end = Date().addingTimeInterval(3)
            while Date() < end, mask.active { waitDelivered(0.05) }
            Check.ok("гирлянда вернулась, указателя рядом нет: прозрачного места не осталось", !s.suppressed && !mask.active)
        }
        g.settings.enabled = false; g.settings.autoHideFullScreen = true; g.settings.hideOnCalls = true; g.sync()
    }
    g.readDisplays = { [] }; g.rebuild()
}

/// Работающую программу перетащили в «Программы» или заменили новой версией, потом сменили вид гирлянды.
@MainActor private func movedAppChecks() {
    let fm = FileManager.default, was = Assets.folder
    let root = fm.temporaryDirectory.appendingPathComponent("glowrim-moved-\(getpid())")
    defer { Assets.folder = was; try? fm.removeItem(at: root) }
    let before = root.appendingPathComponent("Downloads/Resources"), after = root.appendingPathComponent("Applications/Resources")
    do {
        for d in [before, after] { try fm.createDirectory(at: d.deletingLastPathComponent(), withIntermediateDirectories: true) }
        try fm.createDirectory(at: before, withIntermediateDirectories: true)
        for f in try fm.contentsOfDirectory(at: was.url, includingPropertiesForKeys: nil) where ["png", "json", "jpg"].contains(f.pathExtension) {
            try fm.copyItem(at: f, to: before.appendingPathComponent(f.lastPathComponent))
        }
    } catch { return Check.ok("папка для проверки: \(error)", false) }

    Assets.folder = ResourceFolder(before)
    let g = stand(Fake.display("A", 1000, 640, scale: 1, main: true)), first = g.screens[0]
    do { try fm.moveItem(at: before, to: after) } catch { return Check.ok("перенос: \(error)", false) }
    g.settings.model = "cedar"; g.sync()
    Check.ok("программу перенесли: другой вид собран", g.screens.count == 1 && g.screens[0] !== first)

    Check.ok("программу перенесли: картинка для окна настроек читается", Assets.file("preview-cedar.jpg").flatMap { NSImage(contentsOf: $0) } != nil)

    // папки нет совсем: старую версию удалили, новая еще копируется
    let second = g.screens[0]
    Assets.folder = ResourceFolder(before)       // путь, по которому ничего нет
    g.settings.model = "fir"; g.settings.brightness = 0.5; g.sync()
    Check.ok("файлов нет: прежняя гирлянда на месте", g.screens.count == 1 && g.screens[0] === second)
    Check.ok("файлов нет: яркость все равно меняется", second.lightHolders.allSatisfy { abs($0.opacity - 0.5) < 0.001 })
    g.readDisplays = { [] }; g.rebuild()
    Check.ok("файлов нет: окна отключенного монитора убраны", g.screens.isEmpty)
    // монитор подключили, пока файлов нет; файлы вернулись, и следующая сверка собирает гирлянду
    g.readDisplays = { [Fake.display("A", 1000, 640, scale: 1, main: true)] }
    g.rebuild()
    Check.ok("файлов нет: новому монитору пока нечего показать", g.screens.isEmpty)
    Assets.folder = ResourceFolder(after)
    g.sync()
    Check.ok("файлы вернулись: гирлянда собрана", g.screens.count == 1)
    g.readDisplays = { [] }; g.rebuild()
}
