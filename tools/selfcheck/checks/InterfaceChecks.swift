import AppKit

// Живое поведение меню и окон: открытое меню и ползунок. На экран ничего не выводится.
@MainActor func interfaceChecks() {
    trackingChecks()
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
