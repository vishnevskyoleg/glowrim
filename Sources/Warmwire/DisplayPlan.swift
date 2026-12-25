import Foundation

/// Что должно стоять на одном экране: раскладка и все, от чего зависят его окна.
struct DisplaySlot: Equatable, Identifiable {
    var display: DisplayInfo
    var dock: DockInfo
    var layout: GarlandLayout
    var id: String { display.id }

    /// Окна можно оставить: рамки, строка меню, плотность, цвет и вырез прежние. Имя, частота, displayID и «главный» на вид не влияют.
    func looksSame(as o: DisplaySlot) -> Bool {
        let a = display, b = o.display
        guard a.frame == b.frame, a.visibleFrame.maxY == b.visibleFrame.maxY, a.scale == b.scale, a.safeTop == b.safeTop else { return false }
        guard a.colorSpace == b.colorSpace, layout == o.layout else { return false }
        return a.notchLeft == b.notchLeft && a.notchRight == b.notchRight
    }
    /// То, от чего зависит looksSame, одной строкой для журнала.
    var summary: String {
        "\(display.frame), видно \(display.visibleFrame), масштаб \(display.scale), вырез \(display.safeTop), цвет \(display.colorSpace?.name as String? ?? "свой"), Dock \(dock), полос \(layout.strips.count)"
    }
}

/// Какие экраны оставить, пересобрать, добавить и убрать. Чистые функции, проверки в tools/selfcheck/checks.
enum DisplayPlan {
    struct Diff: Equatable {
        var keep: [String] = [], rebuild: [String] = [], add: [String] = [], remove: [String] = []
        var isEmpty: Bool { rebuild.isEmpty && add.isEmpty && remove.isEmpty }
    }

    /// Гирлянда горит на каждом подключенном экране с одними и теми же настройками. Размер считается от самого экрана.
    static func slots(all: [DisplayInfo], metrics: ModelMetrics, edges: Edges, thickness: Thickness, dock: (DisplayInfo) -> DockInfo) -> [DisplaySlot] {
        all.map { d in
            let k = dock(d)
            return DisplaySlot(display: d, dock: k, layout: GarlandLayout.make(display: d, dock: k, metrics: metrics, edges: edges, thickness: thickness))
        }
    }

    /// contentChanged — сменились модель, размер, края, фон или надпись: общие экраны пересобираются все.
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
