import AppKit

// MARK: - Полноэкранные приложения: чистая функция на числах, без обращения к системе (тесты: tools/selfcheck/logiccheck.swift)

enum FullScreen {
    struct Screen { var frame: CGRect; var safeTop: CGFloat = 0 }      // координаты AppKit, ось y вверх
    struct Window { var pid: pid_t; var frame: CGRect; var isMenuBar = false }

    /// Номера экранов, занятых полноэкранным приложением или парой окон Split View.
    ///
    /// На Mac с вырезом полноэкранное окно начинается под камерой (1085 из 1117 pt), а развернутое при скрытом Dock
    /// почти такое же (1084 pt). Поэтому смотрим и размер, и строку меню: на обычном столе ее окно в списке есть.
    static func covered(screens: [Screen], windows: [Window], frontPID: pid_t?, ownPID: pid_t) -> Set<Int> {
        var out = Set<Int>()
        for (i, s) in screens.enumerated() {
            let f = s.frame
            let menuBar = windows.contains { $0.isMenuBar && abs($0.frame.maxY - f.maxY) < 2 && $0.frame.minX < f.maxX - 1 && $0.frame.maxX > f.minX + 1 }
            let apps = windows.filter { !$0.isMenuBar && $0.pid != ownPID }
            // Окно ровно во весь экран у активного приложения: игра или плеер без рамки, строка меню могла выехать
            if apps.contains(where: { $0.pid == frontPID && same($0.frame, f) }) { out.insert(i); continue }
            if menuBar { continue }
            // Без строки меню: окна от нижнего края до верха экрана или до выреза
            let tall = apps.map(\.frame).filter {
                abs($0.minY - f.minY) < 2 && $0.maxY < f.maxY + 2 && $0.maxY > f.maxY - s.safeTop - 2 && $0.minX > f.minX - 2 && $0.maxX < f.maxX + 2
            }.sorted { $0.minX < $1.minX }
            // Одно окно или соседние вместе закрывают ширину; между половинами Split View полоса разделителя
            var x = f.minX
            for w in tall where w.minX <= x + 24 { x = max(x, w.maxX) }
            if x > f.maxX - 2 { out.insert(i) }
        }
        return out
    }

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
    }

    /// Окна из списка macOS: обычные видимые окна приложений и строка меню. mainHeight — высота первого экрана (ось y списка идет вниз).
    static func windows(from list: [[String: Any]], mainHeight: CGFloat) -> [Window] {
        let menuLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let layer = w[kCGWindowLayer as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"],
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01 else { return nil }
            let bar = layer == menuLayer && (w[kCGWindowOwnerName as String] as? String) == "Window Server"
            guard layer == 0 || bar else { return nil }
            return Window(pid: pid, frame: CGRect(x: x, y: mainHeight - y - height, width: width, height: height), isMenuBar: bar)
        }
    }
}
