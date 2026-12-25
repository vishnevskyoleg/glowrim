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
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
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

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
