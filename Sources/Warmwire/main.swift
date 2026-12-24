// Glowrim — прототип: фотореалистичная гирлянда по периметру всех экранов, поверх окон, клики насквозь.
import AppKit
import Carbon.HIToolbox
import SwiftUI
import ServiceManagement
import Combine

// MARK: - Глобальные хоткеи (Carbon, без разрешений): ⌃⌥⌘G — скрыть/показать, ⌃⌥⌘, — настройки

final class HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef?] = []

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let h = HotKeys.handlers[id.id]
            DispatchQueue.main.async { h?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// Возвращает false, если сочетание занято другой программой.
    @discardableResult func register(key: Int, id: UInt32, handler: @escaping () -> Void) -> Bool {
        HotKeys.handlers[id] = handler
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey | cmdKey),
                                     EventHotKeyID(signature: OSType(0x5757_4952), id: id), GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
        return st == noErr
    }
}

// MARK: - Приложение

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let settings = Settings()
    var garland: GarlandController!
    var statusItem: NSStatusItem?
    var settingsSub: AnyCancellable?
    var menus: MenuBuilder!
    var settingsWindow: NSWindow?
    var welcomeWindow: NSWindow?
    var hotKeys: HotKeys?
    var backdropWindow: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        garland = GarlandController(settings: settings)
        menus = MenuBuilder(settings: settings, models: garland.assets.models) { [weak self] in self?.showSettings() }
        menus.onMenuOpen = { [weak self] in self?.hideMenuBarTip() }
        buildMainMenu()

        updateStatusItem()
        settingsSub = settings.changed.receive(on: RunLoop.main).sink { [weak self] in self?.updateStatusItem() }

        let hk = HotKeys()
        let okG = hk.register(key: kVK_ANSI_G, id: 1) { [weak self] in self?.menus.toggleEnabled() }
        GarlandStatus.shared.hotkeyFailed = !okG
        let okR = hk.register(key: kVK_ANSI_R, id: 3) { [weak self] in self?.garland.replayIgnition() }   // режим съемки
        if UserDefaults.standard.bool(forKey: "testSelfCheck") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.selfCheck(hotkeyG: okG, hotkeyR: okR) }
        }
        // второй экземпляр просит показать настройки
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.glowrim.showSettings"), object: nil, queue: .main) { [weak self] _ in
            self?.showSettings()
        }
        hk.register(key: kVK_ANSI_Comma, id: 2) { [weak self] in self?.showSettings() }
        hotKeys = hk

        // Проверка: собственная подложка под гирляндой (чужие окна не трогаем).
        if let bd = UserDefaults.standard.string(forKey: "backdropTest") { showBackdrop(bd) }
        // Проверка сохранения: -testSet "mode=2,model=fur" — меняет настройки обычным путем (с записью) и выходит.
        if let ts = UserDefaults.standard.string(forKey: "testSet") {
            for pair in ts.split(separator: ",") {
                let kv = pair.split(separator: "=").map(String.init)
                guard kv.count == 2 else { continue }
                switch kv[0] {
                case "mode": settings.mode = BlinkMode(rawValue: Int(kv[1]) ?? 0) ?? .twinkle
                case "model": settings.model = kv[1]
                case "thickness": settings.thickness = Thickness(rawValue: Int(kv[1]) ?? 1) ?? .medium
                case "speed": settings.speed = Speed(rawValue: Int(kv[1]) ?? 1) ?? .normal
                case "brightness": settings.brightness = Double(kv[1]) ?? 0.8
                case "edges": settings.edges = Edges(rawValue: Int(kv[1]) ?? 0) ?? .all
                default: break
                }
            }
            UserDefaults.standard.synchronize()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        }

        garland.rebuild()

        // Первый запуск: огни зажигаются волной (~2 с), затем само открывается окно настроек и один раз — подсказка.
        let noWindow = UserDefaults.standard.bool(forKey: "testNoSettings")
        if !settings.firstLaunchDone && !noWindow {
            settings.firstLaunchDone = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) { [weak self] in self?.showWelcome() }
        } else {
            updateDockIcon()
        }
        garland.onBatteryLow = { [weak self] in self?.offerCalmMode() }
        NotificationCenter.default.addObserver(forName: .init("GlowrimShowStore"), object: nil, queue: .main) { [weak self] _ in self?.showStore() }
        // Проверка: раскрыть меню значка в строке меню или быстрое меню Dock (то же, что отдает applicationDockMenu).
        if UserDefaults.standard.bool(forKey: "testStatusMenu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.statusItem?.button?.performClick(nil) }
        }
        if UserDefaults.standard.bool(forKey: "testDockMenu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self else { return }
                let m = self.applicationDockMenu(NSApp)!
                let s = NSScreen.screens[0].visibleFrame
                m.popUp(positioning: nil, at: NSPoint(x: s.maxX - 520, y: s.minY + 420), in: nil)
            }
        }
        // Замер нагрузки в одном процессе: -testToggle 25 — каждые 25 с гирлянда прячется/показывается (быстро),
        // время переключений пишется в /tmp/warmwire-toggle.log.
        let tt = UserDefaults.standard.double(forKey: "testToggle")
        if tt > 0 {
            Timer.scheduledTimer(withTimeInterval: tt, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.settings.enabled.toggle()
                let line = "\(Date().timeIntervalSince1970) \(self.settings.enabled ? "on" : "off")\n"
                if let h = try? FileHandle(forWritingTo: URL(fileURLWithPath: "/tmp/warmwire-toggle.log")) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
                else { try? line.write(toFile: "/tmp/warmwire-toggle.log", atomically: true, encoding: .utf8) }
            }
        }
        if UserDefaults.standard.bool(forKey: "testStore") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.showSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { GarlandStatus.shared.showStore = true }
            }
        }
        if UserDefaults.standard.bool(forKey: "testBattery") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.settings.batteryHintShown = false; self?.offerCalmMode() }
        }
        if UserDefaults.standard.bool(forKey: "testWelcome") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.showWelcome() }
        }
        if UserDefaults.standard.bool(forKey: "testSettingsWindow") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.showSettings() }
        }
        if UserDefaults.standard.bool(forKey: "testTip") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.showSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.showMenuBarTip() }
            }
        }
    }

    /// Самопроверка возможностей (для сборки с песочницей): печатает в stderr и выходит.
    func selfCheck(hotkeyG: Bool, hotkeyR: Bool) {
        var out: [String] = []
        let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        out.append("песочница: \(sandboxed ? "да" : "нет")")
        out.append("хоткей ⌃⌥⌘G: \(hotkeyG ? "работает" : "НЕ зарегистрирован"); ⌃⌥⌘R: \(hotkeyR ? "работает" : "НЕТ")")
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let foreign = list.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) != ProcessInfo.processInfo.processIdentifier }
        let withBounds = foreign.filter { $0[kCGWindowBounds as String] != nil }.count
        let withNames = foreign.filter { !(($0[kCGWindowName as String] as? String) ?? "").isEmpty }.count
        out.append("список окон (полноэкранные, отъезд верха): чужих окон \(foreign.count), с рамками \(withBounds), с заголовками \(withNames)")
        out.append("активное приложение (созвоны): \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "нет")")
        out.append("запущенные приложения видны: \(NSWorkspace.shared.runningApplications.count)")
        let dock = NSScreen.screens.first.map { DockInfo.read(screen: $0) }
        let dd = UserDefaults(suiteName: "com.apple.dock")
        out.append("Dock: сторона \(dock?.side ?? -9), оценка ширины \(Int(dock?.length ?? 0)) pt; настройки Dock читаются: \((dd?.array(forKey: "persistent-apps")?.count ?? 0) > 0 ? "да" : "нет")")
        out.append("монитор движения мыши: \(garland.mouseMonitor != nil ? "установлен" : "НЕТ")")
        out.append("время с последнего нажатия клавиши: \(String(format: "%.1f", CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown))) с")
        if #available(macOS 13.0, *) { out.append("SMAppService (старт при входе): статус \(SMAppService.mainApp.status.rawValue)") }
        out.append("питание: экономия \(GarlandController.computeEco() ? "да" : "нет")")
        out.append("окна гирлянды: \(NSApp.windows.filter { $0 is GarlandPanel && $0.isVisible }.count) видимых панелей")
        out.append("огни: \(garland.unitCount), корзины отсвета: \(garland.glowBucketCount); уменьшить движение: \(garland.reduceMotion ? "да" : "нет")")
        FileHandle.standardError.write((out.joined(separator: "\n") + "\n").data(using: .utf8)!)
        NSApp.terminate(nil)
    }

    /// Экран «Все гирлянды»: лист на окне настроек.
    func showStore() {
        if settingsWindow?.isVisible != true { showSettings() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, let w = self.settingsWindow, w.attachedSheet == nil else {
                return }
            var sheet: NSWindow?
            let view = StoreView(settings: self.settings, models: self.garland.assets.models) {
                if let sh = sheet { w.endSheet(sh) }
                GarlandStatus.shared.showStore = false
            }
            let sh = NSWindow(contentViewController: NSHostingController(rootView: view))
            sheet = sh
            w.beginSheet(sh) { _ in GarlandStatus.shared.showStore = false }
        }
    }

    /// Экран, где сейчас указатель: окна открываются там, где смотрит человек.
    static var screenUnderMouse: NSScreen? {
        let m = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(m) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Окна приложения — над гирляндой (она на уровень ниже Dock), иначе надпись их перекрывает.
    static let aboveGarland = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))

    /// Правый клик по значку в Dock: то же быстрое меню, что у значка в строке меню.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { menus.quickMenu(includeQuit: false) }

    /// Значок в Dock виден, пока открыто окно настроек (или если так выбрано, или значка в строке меню нет).
    func updateDockIcon() {
        let statusVisible = statusItem?.button?.window?.occlusionState.contains(.visible) ?? false
        StatusVisibility.visible = statusVisible && settings.menuBarIcon
        let need = settings.dockIcon || settingsWindow?.isVisible == true || !settings.menuBarIcon || !statusVisible
        let want: NSApplication.ActivationPolicy = need ? .regular : .accessory
        if NSApp.activationPolicy() != want { NSApp.setActivationPolicy(want) }
    }

    func windowWillClose(_ notification: Notification) {
        settings.previewMode = nil
        settings.previewModel = nil
        DispatchQueue.main.async { [weak self] in self?.updateDockIcon() }
    }

    private var tipPanel: NSPanel?
    /// После приветствия: подсказка со стрелкой на значок в строке меню. Держится, пока человек не откроет меню
    /// значка или не закроет подсказку (разбор 24.12, п. 7; раньше — 6 с у окна настроек и только по ключу).
    func showMenuBarTip() {
        hideMenuBarTip()
        let anchor = statusItem?.button?.window.flatMap { w -> NSRect? in
            StatusVisibility.visible || w.occlusionState.contains(.visible) ? w.frame : nil
        }
        let text = NSTextField(wrappingLabelWithString: anchor != nil
            ? L("Glowrim здесь: щелкните значок, чтобы спрятать гирлянду, сменить вид или открыть настройки.")
            : L("Значок Glowrim не поместился в строку меню. Настройки: ⌃⌥⌘ и запятая. Спрятать гирлянду: ⌃⌥⌘G."))
        text.font = .systemFont(ofSize: 13, weight: .medium)
        text.preferredMaxLayoutWidth = 260
        text.frame.size = text.fittingSize
        let close = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L("Закрыть"))!,
                             target: self, action: #selector(closeTip))
        close.isBordered = false
        close.contentTintColor = .secondaryLabelColor
        let arrowH: CGFloat = anchor != nil ? 9 : 0
        let size = NSSize(width: text.frame.width + 56, height: text.frame.height + 24 + arrowH)
        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.intersects(a) } } ?? NSScreen.screens.first
        let v = screen?.visibleFrame ?? .zero
        var x = (anchor?.midX ?? v.midX) - size.width / 2
        x = min(max(x, v.minX + 8), v.maxX - size.width - 8)
        let y = v.maxY - size.height - 6
        let p = NSPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = AppDelegate.aboveGarland
        p.hasShadow = true
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: size.width, height: size.height - arrowH))
        fx.material = .popover; fx.state = .active; fx.wantsLayer = true; fx.layer?.cornerRadius = 10
        root.addSubview(fx)
        if let a = anchor {           // стрелка вверх, на значок
            let ax = a.midX - x
            let arrow = NSImageView(image: NSImage(systemSymbolName: "arrowtriangle.up.fill", accessibilityDescription: nil)!)
            arrow.contentTintColor = NSColor.windowBackgroundColor
            arrow.frame = NSRect(x: ax - 8, y: size.height - arrowH - 3, width: 16, height: arrowH + 4)
            root.addSubview(arrow)
        }
        text.frame.origin = NSPoint(x: 14, y: 12)
        fx.addSubview(text)
        close.frame = NSRect(x: size.width - 32, y: (size.height - arrowH) / 2 - 9, width: 18, height: 18)
        fx.addSubview(close)
        p.contentView = root
        p.setAccessibilityLabel(text.stringValue)
        p.orderFrontRegardless()
        tipPanel = p
    }
    @objc func closeTip() { hideMenuBarTip() }
    func hideMenuBarTip() {
        guard let p = tipPanel else { return }
        tipPanel = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; p.animator().alphaValue = 0 }, completionHandler: { p.orderOut(nil) })
    }

    /// Батарея ниже 20%: предложить (не навязывать) спокойный режим.
    func offerCalmMode() {
        // Не модально и не навсегда: плашка с кнопкой; «Включить» = спокойный режим на 3 часа, потом все возвращается.
        guard !settings.batteryHintShown, settings.mode != .steady, settings.mode != .breathe, batteryPanel == nil else { return }
        settings.batteryHintShown = true
        let label = NSTextField(labelWithString: L("Батарея ниже 20%. Включить спокойный режим?"))
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.sizeToFit()
        let yes = NSButton(title: L("Включить"), target: self, action: #selector(batteryYes))
        let no = NSButton(title: L("Не сейчас"), target: self, action: #selector(batteryNo))
        yes.sizeToFit(); no.sizeToFit()
        let wdt = label.frame.width + yes.frame.width + no.frame.width + 48
        let size = NSSize(width: wdt, height: 40)
        let v = NSScreen.screens[0].visibleFrame
        let p = NSPanel(contentRect: NSRect(x: v.midX - wdt / 2, y: v.maxY - 170, width: wdt, height: 40),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.level = AppDelegate.aboveGarland
        let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        fx.material = .popover; fx.state = .active; fx.wantsLayer = true; fx.layer?.cornerRadius = 10
        label.frame.origin = NSPoint(x: 14, y: (40 - label.frame.height) / 2)
        yes.frame.origin = NSPoint(x: label.frame.maxX + 10, y: 6)
        no.frame.origin = NSPoint(x: yes.frame.maxX + 6, y: 6)
        [label, yes, no].forEach { fx.addSubview($0) }
        p.contentView = fx
        p.orderFrontRegardless()
        batteryPanel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.batteryNo() }
    }
    private var batteryPanel: NSPanel?
    @objc func batteryYes() { settings.calmUntil = Date().addingTimeInterval(3 * 3600); batteryNo() }
    @objc func batteryNo() { batteryPanel?.orderOut(nil); batteryPanel = nil
    }

    // Окно настроек выше гирлянды, только пока Glowrim активен; при переключении на другое приложение — обычный уровень,
    // чтобы окно не висело поверх чужих окон (замечание эксперта UI, этап 6)
    func applicationDidBecomeActive(_ notification: Notification) {
        settingsWindow?.level = AppDelegate.aboveGarland
        welcomeWindow?.level = AppDelegate.aboveGarland
    }
    func applicationDidResignActive(_ notification: Notification) {
        if backdropWindow != nil { return }   // съемка на подложке: окна остаются над ней, даже если активно чужое приложение
        settingsWindow?.level = .normal
        welcomeWindow?.level = .normal
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()       // клик по значку в Dock или повторный запуск приложения
        return true
    }

    func updateStatusItem() {
        if settings.menuBarIcon && statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            statusItem?.button?.image = Icons.statusIcon()
            statusItem?.button?.toolTip = "Glowrim"
            let sm = NSMenu(title: "Status")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.updateDockIcon() }
            sm.delegate = menus
            statusItem?.menu = sm
        } else if !settings.menuBarIcon, let s = statusItem {
            NSStatusBar.system.removeStatusItem(s)
            statusItem = nil
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Приветствие (первый запуск или -testWelcome YES): один экран, после «Готово» окон больше нет.
    func showWelcome() {
        let host = NSHostingController(rootView: WelcomeView(settings: settings, models: garland.assets.models) { [weak self] login in
            if login && !LoginItem.isEnabled { _ = LoginItem.set(true) }
            self?.welcomeWindow?.close(); self?.welcomeWindow = nil
            self?.updateDockIcon()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.showMenuBarTip() }
        })
        let w = SettingsWindow(contentViewController: host)
        w.title = L("Добро пожаловать в Glowrim")
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.level = AppDelegate.aboveGarland
        welcomeWindow = w
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if let s = AppDelegate.screenUnderMouse {
            let v = s.visibleFrame
            w.setFrameOrigin(NSPoint(x: v.midX - w.frame.width / 2, y: v.midY - w.frame.height / 2))
        }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            w.orderFrontRegardless()
        }
    }

    func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings, models: garland.assets.models))
            let w = SettingsWindow(contentViewController: host)
            w.title = L("Настройки Glowrim")
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.level = AppDelegate.aboveGarland
            settingsWindow = w
        }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        // по центру экрана с указателем, внутри области без гирлянды (раньше — всегда главный экран)
        if let w = settingsWindow, let s = AppDelegate.screenUnderMouse {
            let v = s.visibleFrame
            w.setFrameOrigin(NSPoint(x: v.midX - w.frame.width / 2, y: v.midY - w.frame.height / 2))
        }
        // после смены политики активации окно показываем следующим тактом, поверх всех
        DispatchQueue.main.async { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.settingsWindow?.makeKeyAndOrderFront(nil)
            self?.settingsWindow?.orderFrontRegardless()
        }
    }

    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Glowrim")
        let about = NSMenuItem(title: L("О программе Glowrim"), action: #selector(openAboutAction), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        let upd = NSMenuItem(title: L("Проверить обновления…"), action: #selector(Links.Handler.checkUpdates), keyEquivalent: "")
        upd.target = Links.Handler.shared
        appMenu.addItem(upd)
        appMenu.addItem(.separator())
        let pref = NSMenuItem(title: L("Настройки…"), action: #selector(openSettingsAction), keyEquivalent: ",")
        pref.target = self
        appMenu.addItem(pref)
        appMenu.addItem(.separator())
        // «Скрыть приложение» (⌘H) не добавляем: оно прятало бы и гирлянду
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L("Выйти из Glowrim"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let gItem = NSMenuItem()
        let gMenu = NSMenu(title: L("Гирлянда"))
        gMenu.delegate = menus
        gItem.submenu = gMenu
        main.addItem(gItem)

        let wItem = NSMenuItem()
        let wMenu = NSMenu(title: L("Окно"))
        wMenu.addItem(NSMenuItem(title: L("Свернуть"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        wMenu.addItem(NSMenuItem(title: L("Закрыть"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        wItem.submenu = wMenu
        main.addItem(wItem)
        NSApp.mainMenu = main
        NSApp.windowsMenu = wMenu
    }

    @objc func openSettingsAction() { GarlandStatus.shared.settingsTab = .garland; showSettings() }
    @objc func openAboutAction() { GarlandStatus.shared.settingsTab = .about; showSettings() }

    private func showBackdrop(_ kind: String) {
        guard let s = NSScreen.main else { return }
        let colors: [String: NSColor] = ["white": .white, "black": .black,
                                         "blue": NSColor(srgbRed: 0.08, green: 0.35, blue: 0.9, alpha: 1)]
        let w = KeyableWindow(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.backgroundColor = colors[kind] ?? NSColor(srgbRed: 0.07, green: 0.09, blue: 0.16, alpha: 1)
        w.contentView = ClickLogView(frame: NSRect(origin: .zero, size: s.frame.size))   // клики, дошедшие сквозь гирлянду
        // выше обычных окон (иначе активное окно другого приложения перекрывает подложку на кадре), ниже гирлянды
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 2)
        w.isReleasedWhenClosed = false
        w.orderFrontRegardless()
        backdropWindow = w
    }
}

final class KeyableWindow: NSWindow { override var canBecomeKey: Bool { true } }

/// Окно настроек: Esc закрывает (⌘W — через меню «Окно»).
final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

/// Подложка для проверки: пишет каждый полученный клик в /tmp/warmwire-clicks.log.
final class ClickLogView: NSView {
    override func mouseDown(with event: NSEvent) {
        let p = event.locationInWindow
        let line = String(format: "click %.0f %.0f\n", p.x, p.y)
        let url = URL(fileURLWithPath: "/tmp/warmwire-clicks.log")
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// Защита от второго экземпляра: просим уже запущенный показать настройки и выходим.
if let me = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: me).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.glowrim.showSettings"), object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)       // значок в Dock при запуске; после закрытия окна остается строка меню
let delegate = AppDelegate()
app.delegate = delegate
app.run()
