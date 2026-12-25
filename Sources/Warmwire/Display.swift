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
    /// Свободные области слева и справа от выреза, x отсчитывается от левого края этого экрана.
    var notchLeft: CGRect?
    var notchRight: CGRect?
    var isBuiltin: Bool = false
    /// Главный экран: первый в списке macOS, от него отсчитываются координаты.
    var isMain: Bool = false
    var colorSpace: CGColorSpace?
    /// Видеоповтор: displayID экрана, картинку которого этот повторяет; 0 — самостоятельный экран.
    var mirrorOf: UInt32 = 0

    var hasNotch: Bool { safeTop > 0 }
    /// Высота строки меню вместе с вырезом.
    var menuBarHeight: CGFloat { max(frame.maxY - visibleFrame.maxY, safeTop) }

    /// Начало случайного ряда для рисунка веток: зависит только от id, поэтому монитор после переподключения выглядит так же.
    var seed: Int {
        var h: UInt32 = 2_166_136_261
        for b in id.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Int(h & 0x7FFF_FFFF)
    }
}

extension DisplayInfo {
    init(screen s: NSScreen, isMain: Bool) {
        let did = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let uuid = CGDisplayCreateUUIDFromDisplayID(did)?.takeRetainedValue()
        // Без UUID берем производителя, модель и серийный номер: displayID после переподключения другой
        let spare = "display-\(CGDisplayVendorNumber(did))-\(CGDisplayModelNumber(did))-\(CGDisplaySerialNumber(did))"
        let notch = DisplayInfo.notchAreas(width: s.frame.width, left: s.auxiliaryTopLeftArea, right: s.auxiliaryTopRightArea)
        self.init(id: uuid.map { CFUUIDCreateString(nil, $0) as String } ?? spare,
                  displayID: did, name: s.localizedName, frame: s.frame, visibleFrame: s.visibleFrame,
                  scale: s.backingScaleFactor, refresh: s.maximumFramesPerSecond, safeTop: s.safeAreaInsets.top,
                  notchLeft: notch?.left, notchRight: notch?.right,
                  isBuiltin: CGDisplayIsBuiltin(did) != 0, isMain: isMain, colorSpace: s.colorSpace?.cgColorSpace,
                  mirrorOf: CGDisplayMirrorsDisplay(did))
    }

    /// Области у выреза в координатах экрана. Берем только ширину: левая начинается у левого края, правая кончается у правого,
    /// поэтому место экрана среди других мониторов на результат не влияет.
    static func notchAreas(width: CGFloat, left: CGRect?, right: CGRect?) -> (left: CGRect, right: CGRect)? {
        guard let l = left, let r = right, l.width > 0, r.width > 0, l.width + r.width < width else { return nil }
        return (CGRect(x: 0, y: 0, width: l.width, height: l.height),
                CGRect(x: width - r.width, y: 0, width: r.width, height: r.height))
    }

    /// Все экраны сейчас, первый — главный. Единственное место, где логика гирлянды читает NSScreen.screens.
    static func current() -> [DisplayInfo] {
        normalized(NSScreen.screens.enumerated().map { DisplayInfo(screen: $1, isMain: $0 == 0) })
    }

    /// Порядок в списке: без пустых экранов и повторов одной картинки, у каждого свой id, главный ровно один.
    static func normalized(_ raw: [DisplayInfo]) -> [DisplayInfo] {
        let real = raw.filter { $0.frame.width > 0 && $0.frame.height > 0 }
        let numbers = Set(real.map(\.displayID))
        var out: [DisplayInfo] = []
        for d in real {
            if d.mirrorOf != 0, d.mirrorOf != d.displayID, numbers.contains(d.mirrorOf) { continue }
            if out.contains(where: { $0.frame == d.frame }) { continue }
            out.append(d)
        }
        // Одинаковый id у двух экранов: второй получает номер, порядок берем по displayID, а не по списку
        for (_, same) in Dictionary(grouping: out.indices, by: { out[$0].id }) where same.count > 1 {
            let sorted = same.sorted { out[$0].displayID < out[$1].displayID }
            for (n, i) in sorted.enumerated() where n > 0 { out[i].id += "#\(n + 1)" }
        }
        if let main = out.firstIndex(where: \.isMain) ?? out.indices.first {
            for i in out.indices { out[i].isMain = i == main }
        }
        return out
    }

    /// Дешевый отпечаток экранов: рамки, Dock, масштаб. По нему видно, что пора прочитать экраны заново.
    static func fingerprint() -> [CGRect] {
        NSScreen.screens.flatMap { [$0.frame, $0.visibleFrame, CGRect(x: $0.backingScaleFactor, y: $0.safeAreaInsets.top, width: 0, height: 0)] }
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

    /// Человек включил или выключил один экран. Из режимов «все» и «только главный» переходим к выбранным,
    /// остальные подключенные экраны остаются такими, какими он их видит. Выбор отключенных мониторов не трогаем.
    static func set(_ id: String, on: Bool, all: [DisplayInfo], mode: DisplayMode, off: Set<String>) -> (mode: DisplayMode, off: Set<String>) {
        let lit = Set(active(all, mode: mode, off: off).map(\.id))
        var out = off
        for d in all { if lit.contains(d.id) { out.remove(d.id) } else { out.insert(d.id) } }
        if on { out.remove(id) } else { out.insert(id) }
        return (.chosen, out)
    }

    /// Имена для человека, ключ — id. Одинаковые мониторы получают номера слева направо, затем сверху вниз.
    static func titles(_ all: [DisplayInfo]) -> [String: String] {
        func base(_ d: DisplayInfo) -> String {
            let n = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { return n }
            if d.isBuiltin { return Loc.english ? "Built-in display" : "Встроенный экран" }
            return Loc.english ? "Display" : "Экран"
        }
        var out: [String: String] = [:]
        for (name, group) in Dictionary(grouping: all, by: base) {
            let sorted = group.sorted { ($0.frame.minX, -$0.frame.maxY, $0.id) < ($1.frame.minX, -$1.frame.maxY, $1.id) }
            for (i, d) in sorted.enumerated() { out[d.id] = sorted.count > 1 ? "\(name) (\(i + 1))" : name }
        }
        return out
    }

    /// Пополняет запомненные имена (id → имя). Лишнее забываем, подключенные и выключенные экраны остаются всегда.
    static func remember(_ names: [String: String], connected: [DisplayInfo], off: Set<String>, limit: Int = 16) -> [String: String] {
        let now = titles(connected)
        var out = names.merging(now) { $1 }
        for id in names.keys.sorted() where out.count > limit && now[id] == nil && !off.contains(id) { out[id] = nil }
        return out
    }

    /// Выключенные мониторы, которых сейчас нет: выбор хранится до следующего подключения.
    static func offline(_ names: [String: String], connected: [DisplayInfo], off: Set<String>) -> [(id: String, title: String)] {
        let here = Set(connected.map(\.id))
        let away = off.subtracting(here).compactMap { id in names[id].map { (id: id, title: $0) } }
        return away.sorted { ($0.title, $0.id) < ($1.title, $1.id) }
    }
}
