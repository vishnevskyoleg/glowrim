import AppKit

extension GarlandController {
    /// Подписки, от которых зависит видимость. Вызывается один раз из init.
    func observeWorkspace() {
        let wnc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                  NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            wnc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                self?.checkVisibility()
                self?.checkTopWindow()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.checkVisibility(); self?.checkTopWindow() }
                // переход в полный экран анимируется: после него строка меню уже точно убрана
                if n == NSWorkspace.activeSpaceDidChangeNotification { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.checkVisibility() } }
                if n == NSWorkspace.didLaunchApplicationNotification || n == NSWorkspace.didTerminateApplicationNotification {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self?.rebuildIfDockChanged() }   // ширина Dock
                }
            }
        }
        // «Уменьшить движение» включили или выключили на ходу — сразу ровный свет или обратно
        wnc.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sync()
        }
        wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.displaysAsleep = true
            self.screens.forEach { $0.setVisible(false, animated: false); $0.suppressed = true }
            LightDriver.shared.paused = true
        }
        wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.displaysAsleep = false
            self?.checkVisibility(force: true)
        }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
                                                            object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.sync() }
        }
    }

    // MARK: верхняя гирлянда уезжает под строку меню, когда активное окно развернуто до верха экрана

    func checkTopWindow() {
        if !screens.isEmpty && screens.allSatisfy({ $0.suppressed }) { return }   // гирлянда спрятана везде — список окон не опрашиваем
        guard settings.effectiveEdges.top, let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            screens.forEach { $0.slideTop(up: false) }
            return
        }
        let win = list.first { ($0[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }
        let mainH = DisplayInfo.mainHeight
        for s in screens {
            var up = false
            if let b = win?[kCGWindowBounds as String] as? [String: CGFloat] {
                let f = s.display.frame
                let menuH = f.maxY - s.display.visibleFrame.maxY
                let top = mainH - (b["Y"] ?? 0)
                let x = b["X"] ?? 0, w = b["Width"] ?? 0
                up = abs(top - (f.maxY - menuH)) < 4 && x < f.maxX && x + w > f.minX && w > f.width * 0.85
            }
            s.slideTop(up: up)
        }
    }

    static let callApps: Set<String> = ["us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.FaceTime",
                                        "com.cisco.webexmeetingsapp"]

    /// Видимость: выключатель, «спрятать на время», полноэкранное приложение на этом экране, созвон.
    func checkVisibility(force: Bool = false) {
        var fullScreens = Set<Int>()
        let front = NSWorkspace.shared.frontmostApplication
        if settings.autoHideFullScreen,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            fullScreens = FullScreen.covered(
                screens: screens.map { FullScreen.Screen(frame: $0.display.frame, safeTop: $0.display.safeTop) },
                windows: FullScreen.windows(from: list, mainHeight: DisplayInfo.mainHeight),
                frontPID: front?.processIdentifier, ownPID: ProcessInfo.processInfo.processIdentifier)
        }
        // Проверено: Zoom держит большое окно на экране и вне звонка, а камера включена постоянно,
        // поэтому надежно определяется только «приложение созвона впереди». Подпись галочки говорит именно это.
        reason = nil
        let inCall = settings.hideOnCalls && GarlandController.callApps.contains(front?.bundleIdentifier ?? "")
        let tempHidden = settings.hiddenUntil.map { $0 > Date() } ?? false
        let userHidden = !settings.enabled || tempHidden
        if !settings.enabled { reason = nil }
        else if tempHidden { reason = .until(settings.hiddenUntil!) }
        else if inCall { reason = .call }
        else if fullScreens.count == screens.count && !screens.isEmpty { reason = .fullScreen }
        let wave = GarlandController.viaSwitch
        GarlandController.viaSwitch = false
        for (i, s) in screens.enumerated() {
            let want = !displaysAsleep && !userHidden && !fullScreens.contains(i) && !inCall
            guard force || want == s.suppressed else { continue }
            let wasHidden = s.suppressed
            s.suppressed = !want
            if want {
                if wave && wasHidden {
                    // выключатель в окне: огни зажигаются волной по периметру
                    s.setVisible(true, animated: false)
                    Blink.apply(key: s, mode: shownMode, speed: settings.speed, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: eco,
                                reduceMotion: reduceMotion, ignite: true)
                } else {
                    s.setVisible(true, animated: true, duration: 0.25)
                }
            } else if userHidden && wave {
                // выключатель в окне: огни гаснут волной, затем гирлянда уходит
                LightDriver.shared.fadeOut(key: s)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak s] in
                    guard let s, s.suppressed else { return }
                    s.setVisible(false, animated: true, duration: 0.2)
                }
            } else {
                s.setVisible(false, animated: true, duration: 0.25)      // ⌃⌥⌘G, меню, автоскрытие — быстро
            }
        }
        // таймер огней не крутится вхолостую, пока гирлянда спрятана везде (после волны гашения)
        if !screens.isEmpty && screens.allSatisfy({ $0.suppressed }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
                guard let self, self.screens.allSatisfy({ $0.suppressed }) else { return }
                LightDriver.shared.paused = true
            }
        } else if LightDriver.shared.paused && !displaysAsleep {
            LightDriver.shared.paused = false
            LightDriver.shared.tick()
        }
        let text: String?
        switch reason {
        case .until(let d)?: text = "\(L("Спрятана до")) \(d.formatted(date: .omitted, time: .shortened))"
        case .call?: text = L("Спрятана: идет созвон")
        case .fullScreen?: text = L("Спрятана: полноэкранное приложение")
        case nil: text = nil
        }
        if GarlandStatus.shared.reasonText != text { GarlandStatus.shared.reasonText = text }
        GarlandStatus.shared.visible = settings.enabled && (reason.map { _ in false } ?? true)
        onStateChange?()
    }

    // MARK: «Тише, пока печатаю» — без разрешений: время с последнего нажатия клавиши
    func checkTyping() {
        guard settings.calmWhileTyping else { if settings.typingNow { settings.typingNow = false }; return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if idle < 1.5 {
            if typingSince == nil { typingSince = Date() }
            if !settings.typingNow, Date().timeIntervalSince(typingSince!) >= 3 { settings.typingNow = true }
        } else if idle >= 10 {
            typingSince = nil
            if settings.typingNow { settings.typingNow = false }
        } else if idle >= 1.5 && !settings.typingNow {
            typingSince = nil
        }
    }
}
