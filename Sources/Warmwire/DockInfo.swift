import AppKit

/// Геометрия Dock (без разрешений): сторона, видимость и оценка ширины по настройкам Dock.
struct DockInfo: Equatable {
    var side: Int = -1        // 0 низ, 1 лево, 2 право, -1 нет/скрыт
    var length: CGFloat = 0   // ширина вдоль края, pt

    static func read(display: DisplayInfo) -> DockInfo {
        let f = display.frame, v = display.visibleFrame
        var info = DockInfo()
        if v.minY - f.minY > 1 { info.side = 0 } else if v.minX - f.minX > 1 { info.side = 1 } else if f.maxX - v.maxX > 1 { info.side = 2 }
        guard info.side >= 0, let d = UserDefaults(suiteName: "com.apple.dock") else { return info }
        let tile = CGFloat(d.double(forKey: "tilesize") > 0 ? d.double(forKey: "tilesize") : 48)
        let pa = d.array(forKey: "persistent-apps") ?? []
        let po = d.array(forKey: "persistent-others") ?? []
        let ra = d.array(forKey: "recent-apps") ?? []
        let showRecents = d.object(forKey: "show-recents") as? Bool ?? true
        func bid(_ x: Any) -> String? { ((x as? [String: Any])?["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
        let pids = Set(pa.compactMap(bid))
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleIdentifier }
        let extra = Set(running.filter { !pids.contains($0) && $0 != "com.apple.finder" })
        let recents = showRecents ? ra.compactMap(bid).filter { !pids.contains($0) && !extra.contains($0) }.count : 0
        let icons = 1 + pa.count + extra.count + recents + po.count + 1      // Finder … корзина
        let separators = 1 + ((extra.count + recents) > 0 ? 1 : 0)
        info.length = CGFloat(icons) * tile * 1.04 + CGFloat(separators) * tile * 0.38 + tile * 0.4
        let along = info.side == 0 ? f.width : f.height
        info.length = min(info.length, along - 20)
        return info
    }
}
