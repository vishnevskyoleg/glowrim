import AppKit

/// Экран числами. Вся логика раскладки, выбора и видимости работает с этим типом, а не с NSScreen:
/// поэтому ее можно проверить на искусственных наборах мониторов (tools/selfcheck).
struct DisplayInfo: Equatable, Identifiable {
    /// Устойчивый идентификатор: UUID экрана. Не меняется при переподключении, смене порядка и главного экрана.
    var id: String
    /// Номер CGDirectDisplayID, действует только до отключения; в настройки не писать.
    var displayID: UInt32 = 0
    /// Имя для человека, как в Системных настройках.
    var name: String = ""
    /// Координаты AppKit, pt: ось y вверх, начало в левом нижнем углу главного экрана; бывают отрицательными.
    var frame: CGRect
    /// Без строки меню и Dock.
    var visibleFrame: CGRect
    var scale: CGFloat = 2
    /// Наибольшая частота обновления, Гц.
    var refresh: Int = 60
    /// Высота зоны выреза камеры, 0 — выреза нет.
    var safeTop: CGFloat = 0
    /// Свободные области слева и справа от выреза, как их отдает NSScreen.
    var notchLeft: CGRect?
    var notchRight: CGRect?
    var isBuiltin: Bool = false
    /// Главный экран: первый в списке macOS, от него отсчитываются координаты.
    var isMain: Bool = false
    var colorSpace: CGColorSpace?

    var hasNotch: Bool { safeTop > 0 }
    /// Высота строки меню вместе с вырезом.
    var menuBarHeight: CGFloat { max(frame.maxY - visibleFrame.maxY, safeTop) }
}

extension DisplayInfo {
    init(screen s: NSScreen, isMain: Bool) {
        let did = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let uuid = CGDisplayCreateUUIDFromDisplayID(did)?.takeRetainedValue()
        self.init(id: uuid.map { CFUUIDCreateString(nil, $0) as String } ?? "display-\(did)",
                  displayID: did, name: s.localizedName, frame: s.frame, visibleFrame: s.visibleFrame,
                  scale: s.backingScaleFactor, refresh: s.maximumFramesPerSecond, safeTop: s.safeAreaInsets.top,
                  notchLeft: s.auxiliaryTopLeftArea, notchRight: s.auxiliaryTopRightArea,
                  isBuiltin: CGDisplayIsBuiltin(did) != 0, isMain: isMain, colorSpace: s.colorSpace?.cgColorSpace)
    }

    /// Все экраны сейчас, первый — главный. Единственное место, где логика гирлянды читает NSScreen.screens.
    static func current() -> [DisplayInfo] {
        NSScreen.screens.enumerated().map { DisplayInfo(screen: $1, isMain: $0 == 0) }
    }

    /// Высота главного экрана: через нее переводятся координаты CGWindowList (ось y вниз).
    static var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
}

/// На каких экранах горит гирлянда.
enum DisplayMode: Int, CaseIterable, Identifiable {
    case all = 0, main, chosen
    var id: Int { rawValue }
}

enum DisplaySelection {
    /// Экраны с гирляндой, порядок сохраняется. off — UUID экранов, выключенных человеком, действует в режиме chosen.
    /// Незнакомый экран в этом режиме включен, как в 1.0.1.
    static func active(_ all: [DisplayInfo], mode: DisplayMode, off: Set<String>) -> [DisplayInfo] {
        switch mode {
        case .all: return all
        case .main: return all.filter(\.isMain)
        case .chosen: return all.filter { !off.contains($0.id) }
        }
    }

    /// Экран для надписи и огней вокруг выреза: с вырезом, а если такого нет, главный.
    static func signHost(_ all: [DisplayInfo]) -> DisplayInfo? {
        all.first(where: \.hasNotch) ?? all.first(where: \.isMain) ?? all.first
    }
}
