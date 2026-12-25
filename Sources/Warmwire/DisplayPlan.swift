import Foundation

/// Что должно стоять на одном экране: раскладка и все, от чего зависят его окна.
struct DisplaySlot: Equatable, Identifiable {
    var display: DisplayInfo
    var dock: DockInfo
    /// Здесь надпись или огни вокруг выреза.
    var hostsSign: Bool
    var layout: GarlandLayout
    var id: String { display.id }

    /// Окна можно оставить: рамки, строка меню, плотность, цвет и надпись прежние. Имя, частота, displayID и «главный» на вид не влияют.
    func looksSame(as o: DisplaySlot) -> Bool {
        let a = display, b = o.display
        guard a.frame == b.frame, a.visibleFrame.maxY == b.visibleFrame.maxY, a.scale == b.scale, a.safeTop == b.safeTop else { return false }
        guard a.colorSpace == b.colorSpace, hostsSign == o.hostsSign, layout == o.layout else { return false }
        return !hostsSign || (a.notchLeft == b.notchLeft && a.notchRight == b.notchRight)
    }
}

/// Какие экраны оставить, пересобрать, добавить и убрать. Чистые функции, проверки в tools/selfcheck/checks.
enum DisplayPlan {
    struct Diff: Equatable {
        var keep: [String] = [], rebuild: [String] = [], add: [String] = [], remove: [String] = []
        var isEmpty: Bool { rebuild.isEmpty && add.isEmpty && remove.isEmpty }
    }

    /// Экраны с гирляндой по выбору человека. Надпись достается одному из них: с вырезом, а если такого нет, главному.
    static func slots(all: [DisplayInfo], mode: DisplayMode, off: Set<String>, usesSign: Bool, metrics: ModelMetrics, edges: Edges,
                      thickness: Thickness, dock: (DisplayInfo) -> DockInfo) -> [DisplaySlot] {
        let active = DisplaySelection.active(all, mode: mode, off: off)
        let host = usesSign ? DisplaySelection.signHost(active)?.id : nil
        return active.map { d in
            let k = dock(d)
            return DisplaySlot(display: d, dock: k, hostsSign: d.id == host,
                               layout: GarlandLayout.make(display: d, dock: k, metrics: metrics, edges: edges, thickness: thickness))
        }
    }

    /// contentChanged — сменились модель, размер или края: общие экраны пересобираются все.
    static func diff(old: [DisplaySlot], new: [DisplaySlot], contentChanged: Bool = false) -> Diff {
        var out = Diff()
        for n in new {
            guard let o = old.first(where: { $0.id == n.id }) else { out.add.append(n.id); continue }
            if !contentChanged && o.looksSame(as: n) { out.keep.append(n.id) } else { out.rebuild.append(n.id) }
        }
        out.remove = old.map(\.id).filter { id in !new.contains { $0.id == id } }
        return out
    }
}

/// Склейка пачки событий: при подключении монитора macOS присылает их подряд. Ждем тишины, но не дольше maxWait от первого.
struct EventBurst {
    var quiet: TimeInterval = 0.3
    var maxWait: TimeInterval = 1.5
    private var first: TimeInterval?

    /// Через сколько секунд после этого события пересобирать.
    mutating func delay(at now: TimeInterval) -> TimeInterval {
        let start = first ?? now
        first = start
        return max(0, min(quiet, start + maxWait - now))
    }
    mutating func reset() { first = nil }
}
