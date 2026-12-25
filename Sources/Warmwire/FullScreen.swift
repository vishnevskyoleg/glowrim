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
            let menuBar: Bool = windows.contains { (w: Window) -> Bool in w.isMenuBar && isMenuBar(w.frame, on: f) }
            let apps = windows.filter { !$0.isMenuBar && $0.pid != ownPID }
            // Окно ровно во весь экран у активного приложения: игра или плеер без рамки, строка меню могла выехать
            if apps.contains(where: { $0.pid == frontPID && same($0.frame, f) }) { out.insert(i); continue }
            if menuBar { continue }
            // Без строки меню: окна от нижнего края до верха экрана или до выреза
            let frames: [CGRect] = apps.map(\.frame)
            let fitting: [CGRect] = frames.filter { (w: CGRect) -> Bool in isTall(w, on: f, safeTop: s.safeTop) }
            let tall: [CGRect] = fitting.sorted { (a: CGRect, b: CGRect) -> Bool in a.minX < b.minX }
            // Одно окно или соседние вместе закрывают ширину; между половинами Split View полоса разделителя
            var x = f.minX
            for w in tall where w.minX <= x + 24 { x = max(x, w.maxX) }
            if x > f.maxX - 2 { out.insert(i) }
        }
        return out
    }

    // Условия ниже разбиты на шаги с явными типами: одно длинное выражение компилятор на GitHub Actions не успевает разобрать.

    /// Строка меню у верхнего края этого экрана.
    private static func isMenuBar(_ w: CGRect, on f: CGRect) -> Bool {
        let topGap: CGFloat = abs(w.maxY - f.maxY)
        let right: CGFloat = f.maxX - 1
        let left: CGFloat = f.minX + 1
        guard topGap < 2 else { return false }
        return w.minX < right && w.maxX > left
    }

    /// Окно от нижнего края экрана до верха или до выреза, не шире экрана.
    private static func isTall(_ w: CGRect, on f: CGRect, safeTop: CGFloat) -> Bool {
        let bottomGap: CGFloat = abs(w.minY - f.minY)
        let topMax: CGFloat = f.maxY + 2
        let topMin: CGFloat = f.maxY - safeTop - 2
        let left: CGFloat = f.minX - 2
        let right: CGFloat = f.maxX + 2
        guard bottomGap < 2 else { return false }
        guard w.maxY < topMax, w.maxY > topMin else { return false }
        return w.minX > left && w.maxX < right
    }

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        let dx: CGFloat = abs(a.minX - b.minX)
        let dy: CGFloat = abs(a.minY - b.minY)
        let dw: CGFloat = abs(a.width - b.width)
        let dh: CGFloat = abs(a.height - b.height)
        return dx < 1 && dy < 1 && dw < 1 && dh < 1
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
