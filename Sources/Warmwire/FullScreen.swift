import AppKit

// MARK: - Полноэкранные приложения: чистая функция на числах, без обращения к системе
// Проверки: tools/selfcheck/logiccheck.swift и checks/VisibilityChecks.swift

enum FullScreen {
    struct Screen {
        var frame: CGRect                     // координаты AppKit, ось y вверх
        var safeTop: CGFloat = 0
        var isMain = true
        /// Рабочий стол (окно Finder с ярлыками) на этом экране раньше был виден, а сейчас его нет: открыт другой Space без стола.
        var desktopGone = false
    }
    struct Window {
        var pid: pid_t
        var frame: CGRect
        var isMenuBar = false
        var layer = 0
    }
    /// Настройки macOS и режим активной программы, без которых развернутое окно не отличить от полноэкранного.
    struct Context {
        /// «Мониторы с отдельными Spaces». Если выключено, строка меню есть только на главном экране.
        var separateSpaces = true
        /// Строка меню на столе прячется сама (Системные настройки, «Пункт управления»).
        var menuBarAutoHides = false
        /// Строка меню остается видна и в полноэкранном режиме.
        var menuBarInFullScreen = false
        /// Активная программа сама убрала строку меню или Dock: игра, плеер, презентация.
        var frontHidesUI = false
        /// Активная программа в обычном полноэкранном режиме macOS.
        var frontFullScreen = false
    }
    struct Coverage: Equatable {
        /// Полноэкранный Space macOS, в том числе Split View. Выход из него всегда меняет Space.
        var native = Set<Int>()
        /// Окно без рамки во весь экран на обычном столе. Выход из него macOS может не сообщить.
        var borderless = Set<Int>()
        var all: Set<Int> { native.union(borderless) }
    }

    /// Номера экранов, занятых полноэкранной программой или парой окон Split View. Окна идут от верхнего к нижнему, как в списке macOS.
    ///
    /// На Mac с вырезом полноэкранное окно начинается под камерой (1085 из 1117 pt), а развернутое при скрытом Dock
    /// почти такое же (1084 pt). Поэтому смотрим и размер, и строку меню: на обычном столе ее окно в списке есть.
    static func coverage(screens: [Screen], windows: [Window], frontPID: pid_t?, ownPID: pid_t, context c: Context = Context(),
                         isRegular: (pid_t) -> Bool = { _ in false }) -> Coverage {
        var out = Coverage()
        let mainMenuBar: Bool = screens.contains { s in s.isMain && windows.contains { $0.isMenuBar && isMenuBar($0.frame, on: s.frame) } }
        for (i, s) in screens.enumerated() {
            let f = s.frame
            let bar: CGRect? = windows.first { (w: Window) -> Bool in w.isMenuBar && isMenuBar(w.frame, on: f) }?.frame
            let apps: [Window] = windows.filter { !$0.isMenuBar && $0.pid != ownPID }
            let ordinary: [Window] = apps.filter { $0.layer == 0 }

            // 1. Полноэкранный Space
            let sharedSecondary: Bool = !c.separateSpaces && !s.isMain
            // Здесь строки меню нет и на обычном столе, поэтому ее отсутствие ничего не доказывает
            let ambiguous: Bool = c.menuBarAutoHides || sharedSecondary
            let frontHere: Bool = ordinary.contains { $0.pid == frontPID && isTall($0.frame, on: f, topInset: max(s.safeTop, bar?.height ?? 0)) }
            let mainBarGone: Bool = sharedSecondary && !c.menuBarAutoHides && !mainMenuBar && screens.contains { $0.isMain }
            let proof: Bool = s.desktopGone || (c.frontFullScreen && frontHere) || mainBarGone
            if fills(ordinary, screen: f, topInset: s.safeTop) {
                if proof || (bar == nil && !ambiguous) { out.native.insert(i); continue }
            } else if let bar, c.menuBarInFullScreen, proof, fills(ordinary, screen: f, topInset: bar.height) {
                out.native.insert(i); continue       // полный экран под видимой строкой меню
            }

            // 2. Окно без рамки ровно во весь экран
            // Без своей строки меню развернутое окно тоже занимает весь экран: нужен признак, что программа убрала интерфейс macOS
            let trusted: Bool = !ambiguous || c.frontHidesUI
            let shield = Int(CGShieldingWindowLevel())
            if apps.contains(where: { (w: Window) -> Bool in
                guard w.pid == frontPID, same(w.frame, f) else { return false }
                if w.layer < GarlandPanel.garlandLevel.rawValue { return trusted }
                return c.frontHidesUI || bar == nil && !ambiguous || w.layer >= shield    // показ презентации, захваченный экран
            }) { out.borderless.insert(i); continue }
            // Фильм или игра на этом экране, а работают на соседнем
            if !ambiguous, let top = ordinary.firstIndex(where: { same($0.frame, f) }), isRegular(ordinary[top].pid) {
                let hidden: Bool = ordinary[..<top].contains { (w: Window) -> Bool in
                    let part = w.frame.intersection(f)
                    return !part.isNull && w.pid != ordinary[top].pid && part.width * part.height > f.width * f.height / 3
                }
                if !hidden { out.borderless.insert(i) }
            }
        }
        return out
    }

    static func covered(screens: [Screen], windows: [Window], frontPID: pid_t?, ownPID: pid_t) -> Set<Int> {
        coverage(screens: screens, windows: windows, frontPID: frontPID, ownPID: ownPID).all
    }

    /// Экраны, где окно развернуто до строки меню: верх гирлянды там приподнимается, чтобы не закрывать вкладки.
    /// На экране с окном активной программы смотрим это окно, на остальных верхнее обычное.
    static func toppedOut(displays: [DisplayInfo], windows: [Window], frontPID: pid_t?, ownPID: pid_t) -> Set<String> {
        if frontPID == ownPID { return [] }      // открыты настройки: гирлянду показываем целиком
        var out = Set<String>()
        for d in displays {
            let f = d.frame
            let here: [Window] = windows.filter { (w: Window) -> Bool in
                guard w.layer == 0, !w.isMenuBar, w.pid != ownPID else { return false }
                let part = w.frame.intersection(f)
                return !part.isNull && part.width > 120 && part.height > 120      // край окна с соседнего экрана и мелкие служебные не в счет
            }
            guard let w = here.first(where: { $0.pid == frontPID }) ?? here.first else { continue }
            let part = w.frame.intersection(f)
            if abs(w.frame.maxY - d.visibleFrame.maxY) < 4 && part.width > f.width * 0.85 { out.insert(d.id) }
        }
        return out
    }

    // Условия ниже разбиты на шаги с явными типами: одно длинное выражение компилятор на GitHub Actions не успевает разобрать.

    /// Окна от нижнего края до верха экрана (или до выреза) вместе закрывают ширину: одно окно или соседние,
    /// между половинами Split View полоса разделителя.
    private static func fills(_ windows: [Window], screen f: CGRect, topInset: CGFloat) -> Bool {
        let frames: [CGRect] = windows.map(\.frame)
        let fitting: [CGRect] = frames.filter { (w: CGRect) -> Bool in isTall(w, on: f, topInset: topInset) }
        let tall: [CGRect] = fitting.sorted { (a: CGRect, b: CGRect) -> Bool in a.minX < b.minX }
        var x = f.minX
        for w in tall where w.minX <= x + 24 { x = max(x, w.maxX) }
        return x > f.maxX - 2
    }

    /// Строка меню у верхнего края этого экрана.
    private static func isMenuBar(_ w: CGRect, on f: CGRect) -> Bool {
        let topGap: CGFloat = abs(w.maxY - f.maxY)
        let right: CGFloat = f.maxX - 1
        let left: CGFloat = f.minX + 1
        guard topGap < 2 else { return false }
        return w.minX < right && w.maxX > left
    }

    /// Окно от нижнего края экрана до верха, до выреза или до строки меню, не шире экрана.
    private static func isTall(_ w: CGRect, on f: CGRect, topInset: CGFloat) -> Bool {
        let bottomGap: CGFloat = abs(w.minY - f.minY)
        let topMax: CGFloat = f.maxY + 2
        let topMin: CGFloat = f.maxY - topInset - 2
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

    // MARK: разбор списка окон macOS

    /// Видимые окна программ и строка меню. mainHeight — высота первого экрана (ось y списка идет вниз).
    /// Из окон выше обычных нужны только большие: панели строки меню и значки отбрасываем сразу.
    static func windows(from list: [[String: Any]], mainHeight: CGFloat) -> [Window] {
        let menuLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
        return list.compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, layer >= 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, let frame = frame(of: w, mainHeight: mainHeight),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01 else { return nil }
            let bar = layer == menuLayer && (w[kCGWindowOwnerName as String] as? String) == "Window Server"
            guard layer == 0 || bar || (frame.width >= 640 && frame.height >= 400) else { return nil }
            return Window(pid: pid, frame: frame, isMenuBar: bar, layer: layer)
        }
    }

    /// Рамки рабочего стола (окна Finder с ярлыками), по одной на экран.
    static func desktops(from list: [[String: Any]], mainHeight: CGFloat) -> [CGRect] {
        let layer = Int(CGWindowLevelForKey(.desktopIconWindow))
        return list.compactMap { w in (w[kCGWindowLayer as String] as? Int) == layer ? frame(of: w, mainHeight: mainHeight) : nil }
    }

    private static func frame(of w: [String: Any], mainHeight: CGFloat) -> CGRect? {
        guard let b = w[kCGWindowBounds as String] as? [String: CGFloat],
              let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"] else { return nil }
        return CGRect(x: x, y: mainHeight - y - height, width: width, height: height)
    }
}
