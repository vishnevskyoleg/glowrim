import AppKit

// MARK: - Окно-панель

final class GarlandPanel: NSPanel {
    init(frame: NSRect, level: NSWindow.Level) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true          // клики проходят насквозь
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        sharingType = .readOnly            // попадает в скриншоты и запись экрана (для роликов)
        self.level = level
        collectionBehavior = GarlandPanel.behavior(fullScreen: false)
        isExcludedFromWindowsMenu = true   // гирлянда не попадает в меню «Окно»
        setAccessibilityElement(false)     // и не мешает VoiceOver
        let v = NSView(frame: NSRect(origin: .zero, size: frame.size))
        v.wantsLayer = true
        v.layer = CALayer()
        v.layer?.masksToBounds = true
        contentView = v
    }
    /// Ниже Dock и строки меню, выше окон.
    static let garlandLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)

    /// На всех Spaces, при Mission Control стоит на месте, в ⌘` не участвует. Поверх чужого полного экрана только если человек
    /// выключил «Прятать в полноэкранных приложениях»: иначе macOS сама не пускает туда гирлянду, без вспышки на время перехода.
    static func behavior(fullScreen: Bool) -> NSWindow.CollectionBehavior {
        fullScreen ? [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary] : [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }
    func setFullScreenAllowed(_ on: Bool) {
        let b = GarlandPanel.behavior(fullScreen: on)
        if collectionBehavior != b { collectionBehavior = b }
    }

    /// Проверки без экрана: если задано, окно не появляется, а только сообщает, что его показали (true) или убрали (false).
    static var probe: ((GarlandPanel, Bool) -> Void)?
    override func orderFrontRegardless() {
        if let p = GarlandPanel.probe { p(self, true) } else { super.orderFrontRegardless() }
    }
    override func orderOut(_ sender: Any?) {
        if let p = GarlandPanel.probe { p(self, false) } else { super.orderOut(sender) }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
