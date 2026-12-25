import AppKit

/// Настройки Dock, прочитанные один раз на все экраны: сколько значков и какого размера.
struct DockContents: Equatable {
    var tile: CGFloat = 48
    var icons: Int = 0
    var separators: Int = 1

    /// Оценка длины Dock вдоль края, pt.
    var length: CGFloat { icons == 0 ? 0 : CGFloat(icons) * tile * 1.04 + CGFloat(separators) * tile * 0.38 + tile * 0.4 }

    /// Стоит ли значок самого Glowrim в Dock надолго. При запуске и при открытых настройках он появляется на время,
    /// и macOS о его уходе не сообщает: гирлянда на такой значок не рассчитывает.
    static var ownIconStays = false

    /// Программы вне закрепленных, у которых сейчас есть значок в Dock.
    static func extraIcons(running: [String], pinned: Set<String>, own: String?, ownStays: Bool) -> Set<String> {
        var ids = Set(running)
        if let own { if ownStays { ids.insert(own) } else { ids.remove(own) } }
        return ids.subtracting(pinned).subtracting(["com.apple.finder"])
    }

    static func read() -> DockContents {
        guard let d = UserDefaults(suiteName: "com.apple.dock") else { return DockContents() }
        let tile = CGFloat(d.double(forKey: "tilesize") > 0 ? d.double(forKey: "tilesize") : 48)
        let pa = d.array(forKey: "persistent-apps") ?? []
        let po = d.array(forKey: "persistent-others") ?? []
        let ra = d.array(forKey: "recent-apps") ?? []
        let showRecents = d.object(forKey: "show-recents") as? Bool ?? true
        func bid(_ x: Any) -> String? { ((x as? [String: Any])?["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
        let pids = Set(pa.compactMap(bid))
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleIdentifier }
        let extra = extraIcons(running: running, pinned: pids, own: Bundle.main.bundleIdentifier, ownStays: ownIconStays)
        let recents = showRecents ? ra.compactMap(bid).filter { !pids.contains($0) && !extra.contains($0) }.count : 0
        return DockContents(tile: tile, icons: 1 + pa.count + extra.count + recents + po.count + 1,      // Finder … корзина
                            separators: 1 + ((extra.count + recents) > 0 ? 1 : 0))
    }
}

/// Геометрия Dock (без разрешений): сторона, видимость и оценка ширины по настройкам Dock.
struct DockInfo: Equatable {
    var side: Int = -1        // 0 низ, 1 лево, 2 право, -1 нет/скрыт
    var length: CGFloat = 0   // ширина вдоль края, pt

    /// Скрытый Dock оставляет у края 1–4 pt, самый мелкий видимый занимает больше 16.
    static let visibleInset: CGFloat = 8

    /// Dock есть только на том экране, у которого он отнял место в visibleFrame.
    static func make(display: DisplayInfo, contents: DockContents) -> DockInfo {
        let f = display.frame, v = display.visibleFrame
        var info = DockInfo()
        if v.minY - f.minY > visibleInset { info.side = 0 }
        else if v.minX - f.minX > visibleInset { info.side = 1 }
        else if f.maxX - v.maxX > visibleInset { info.side = 2 }
        guard info.side >= 0 else { return info }
        info.length = min(contents.length, (info.side == 0 ? f.width : f.height) - 20)
        return info
    }

    static func read(display: DisplayInfo) -> DockInfo { make(display: display, contents: DockContents.read()) }
}
