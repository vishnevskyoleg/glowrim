import CoreGraphics

// Правила для окон гирлянды: чистые функции на числах, без обращения к системе. Ими пользуется displaycheck.swift,
// а tools/ci/rules.sh проверяет их самих на искусственных наборах. Координаты как в списке окон macOS: ось y вниз.

struct Monitor: Equatable {
    var id: UInt32
    var frame: CGRect
    /// Часть экрана без строки меню и Dock.
    var visible: CGRect
    var name = ""
    /// Оценка длины Dock на этом экране; nil — неизвестна.
    var dockLength: CGFloat?
    var menuHeight: CGFloat { visible.minY - frame.minY }
}

enum PanelRules {
    /// Верхняя гирлянда уезжает под строку меню, поэтому вверх разрешен запас.
    static let slideUp: CGFloat = 160

    /// Экран, которому принадлежит окно: касается его левого, правого или нижнего края либо строки меню и не выходит за бока и низ.
    static func owner(of w: CGRect, in monitors: [Monitor]) -> UInt32? {
        let fits: [Monitor] = monitors.filter { m in
            let f = m.frame
            guard w.minX >= f.minX - 1, w.maxX <= f.maxX + 1, w.maxY <= f.maxY + 1, w.maxY > f.minY else { return false }
            guard w.minY >= f.minY - slideUp else { return false }
            let left = abs(w.minX - f.minX) < 2, right = abs(w.maxX - f.maxX) < 2, bottom = abs(w.maxY - f.maxY) < 2
            return left || right || bottom || w.minY < m.visible.minY + 2
        }
        // уехавшее вверх окно может попасть и на соседний экран сверху: берем тот, где лежит середина окна, иначе первый
        return (fits.first { $0.frame.contains(CGPoint(x: w.midX, y: w.midY)) } ?? fits.first)?.id
    }

    /// Замечания к набору окон. lit — экраны, где гирлянда должна гореть; на остальных окон быть не должно.
    static func problems(panels: [CGRect], monitors: [Monitor], lit: Set<UInt32>, dockLength: CGFloat? = nil) -> [String] {
        var out: [String] = []
        var byMonitor: [UInt32: [CGRect]] = [:]
        for w in panels {
            if let id = owner(of: w, in: monitors) { byMonitor[id, default: []].append(w) } else { out.append("окно вне экранов: \(text(w))") }
        }
        for m in monitors {
            let own = byMonitor[m.id] ?? [], label = "экран \(m.id) \(text(m.frame))"
            if !lit.contains(m.id) {
                if !own.isEmpty { out.append("\(label): лишние окна, \(own.count)") }
                continue
            }
            if own.isEmpty { out.append("\(label): гирлянды нет"); continue }
            for (i, a) in own.enumerated() where own[..<i].contains(where: { near($0, a) }) { out.append("\(label): окно-дубль \(text(a))") }
            let f = m.frame
            let wide = own.filter { $0.width > f.width * 0.98 }, tall = own.filter { $0.height > (f.height - m.menuHeight) * 0.98 }
            if !wide.contains(where: { $0.midY < f.midY }) { out.append("\(label): нет верхней полосы во всю ширину") }
            if !tall.contains(where: { abs($0.minX - f.minX) < 2 }) { out.append("\(label): нет левой полосы во всю высоту") }
            if !tall.contains(where: { abs($0.maxX - f.maxX) < 2 }) { out.append("\(label): нет правой полосы во всю высоту") }
            // Широкий Dock может занять весь низ, тогда нижней полосы нет по замыслу. Место есть, если сбоку от Dock
            // остается больше угловой детали и еще 60 pt; без оценки длины Dock требование не снимаем.
            let dockBelow = f.maxY - m.visible.maxY > 8
            let corner = own.filter { abs($0.width - $0.height) < 1 }.map(\.width).max() ?? 0
            let free = (f.width - (m.dockLength ?? dockLength ?? 0)) / 2 - 9
            if !dockBelow || free > corner + 60, !wide.contains(where: { abs($0.maxY - f.maxY) < 2 }) { out.append("\(label): нет нижней полосы") }
        }
        return out
    }

    static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        let dx = abs(a.minX - b.minX), dy = abs(a.minY - b.minY), dw = abs(a.width - b.width), dh = abs(a.height - b.height)
        return dx < 1 && dy < 1 && dw < 1 && dh < 1
    }

    static func same(_ a: [CGRect], _ b: [CGRect]) -> Bool {
        a.count == b.count && a.allSatisfy { x in b.contains { near($0, x) } }
    }

    static func text(_ r: CGRect) -> String { "(\(Int(r.minX)), \(Int(r.minY)), \(Int(r.width))×\(Int(r.height)))" }
}
