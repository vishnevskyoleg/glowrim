import AppKit
import Carbon.HIToolbox

// MARK: - Глобальные клавиши (Carbon, без разрешений)

/// Сочетание на выбор. Свое сочетание записать нельзя, зато есть запасные на случай, если первое занято.
enum KeyCombo: Int, CaseIterable, Identifiable {
    case ctrlOptCmdG = 0, ctrlOptShiftG, ctrlOptCmdL, ctrlOptCmdComma, ctrlOptShiftComma, off
    var id: Int { rawValue }

    static let toggleChoices: [KeyCombo] = [.ctrlOptCmdG, .ctrlOptShiftG, .ctrlOptCmdL, .off]
    static let settingsChoices: [KeyCombo] = [.ctrlOptCmdComma, .ctrlOptShiftComma, .off]

    var keyCode: Int {
        switch self {
        case .ctrlOptCmdG, .ctrlOptShiftG: return kVK_ANSI_G
        case .ctrlOptCmdL: return kVK_ANSI_L
        case .ctrlOptCmdComma, .ctrlOptShiftComma: return kVK_ANSI_Comma
        case .off: return -1
        }
    }
    private var letter: String {
        switch self {
        case .ctrlOptCmdG, .ctrlOptShiftG: return "g"
        case .ctrlOptCmdL: return "l"
        case .ctrlOptCmdComma, .ctrlOptShiftComma: return ","
        case .off: return ""
        }
    }
    private var shift: Bool { self == .ctrlOptShiftG || self == .ctrlOptShiftComma }

    var carbonModifiers: Int { controlKey | optionKey | (shift ? shiftKey : cmdKey) }
    /// Для пункта меню: рядом с действием видно то же сочетание.
    var menuKey: String { letter }
    var menuModifiers: NSEvent.ModifierFlags { self == .off ? [] : (shift ? [.control, .option, .shift] : [.control, .option, .command]) }
    /// «⌃⌥⌘G», для «выключено» пусто.
    var symbols: String { self == .off ? "" : (shift ? "⌃⌥⇧" : "⌃⌥⌘") + letter.uppercased() }
    var title: String { self == .off ? L("Без клавиш") : symbols }
    /// Для VoiceOver: значки он читает по-разному, слова одинаково.
    var spoken: String {
        if self == .off { return L("Без клавиш") }
        let last = letter == "," ? L("запятая") : letter.uppercased()
        return "Control Option \(shift ? "Shift" : "Command") \(last)"
    }
}

/// Действие, которому можно назначить сочетание.
enum KeyAction: UInt32 { case toggle = 1, settings = 2, replay = 3 }

final class HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]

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

    /// Назначает действию сочетание вместо прежнего. false: macOS отказала.
    @discardableResult func set(_ action: KeyAction, _ combo: KeyCombo, handler: @escaping () -> Void) -> Bool {
        clear(action)
        guard combo != .off else { return true }
        return register(action, keyCode: combo.keyCode, modifiers: combo.carbonModifiers, handler: handler)
    }

    @discardableResult func register(_ action: KeyAction, keyCode: Int, modifiers: Int, handler: @escaping () -> Void) -> Bool {
        clear(action)
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers),
                                     EventHotKeyID(signature: OSType(0x5757_4952), id: action.rawValue), GetApplicationEventTarget(), 0, &ref)
        guard st == noErr, let ref else { return false }
        refs[action.rawValue] = ref
        HotKeys.handlers[action.rawValue] = handler
        return true
    }

    private func clear(_ action: KeyAction) {
        if let r = refs.removeValue(forKey: action.rawValue) { UnregisterEventHotKey(r) }
        HotKeys.handlers[action.rawValue] = nil
    }

    /// Сочетание занято самой macOS (Системные настройки → Клавиатура). О сочетаниях других программ
    /// macOS не сообщает: RegisterEventHotKey успешен, даже если его уже держит другая программа.
    static func takenBySystem(_ combo: KeyCombo, system: [[String: Any]] = systemKeys()) -> Bool {
        guard combo != .off else { return false }
        let mask = controlKey | optionKey | cmdKey | shiftKey
        return system.contains {
            ($0[kHISymbolicHotKeyEnabled as String] as? NSNumber)?.boolValue == true
                && ($0[kHISymbolicHotKeyCode as String] as? NSNumber)?.intValue == combo.keyCode
                && (($0[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.intValue ?? 0) & mask == combo.carbonModifiers
        }
    }

    static func systemKeys() -> [[String: Any]] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr else { return [] }
        return list?.takeRetainedValue() as? [[String: Any]] ?? []
    }
}
