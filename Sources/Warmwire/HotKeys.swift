import AppKit
import Carbon.HIToolbox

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
