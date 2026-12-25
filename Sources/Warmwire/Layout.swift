import Foundation

/// Размеры деталей модели, от которых зависит раскладка, в px детали.
struct ModelMetrics: Equatable {
    var hOut: CGFloat
    var arm: CGFloat = 0
    var overlap: CGFloat = 120
    /// Сторона угловой детали; nil — у модели нет угла.
    var corner: CGFloat?
    /// Ширины прямых участков и конца ветки, px детали.
    var strips: [CGFloat] = []
    var end: CGFloat = 0
}

/// Раскладка гирлянды одного экрана: только числа, без окон и картинок. Рисует ScreenGarland.
struct GarlandLayout: Equatable {
    enum Side: Int { case top, right, left, bottom }
    enum Corner: Int { case topLeft, topRight, bottomRight, bottomLeft }

    /// Участок веток вдоль края от from до to; endAtStart и endAtEnd — естественный конец ветки (у Dock).
    struct Segment: Equatable { var from: CGFloat; var to: CGFloat; var endAtStart = false; var endAtEnd = false }

    /// Окно вдоль края. frame — координаты AppKit, остальное — в координатах окна и полосы.
    struct Strip: Equatable {
        var side: Side
        var frame: CGRect
        var center: CGPoint
        var angle: CGFloat
        var length: CGFloat
        var overhang: CGFloat
        var segments: [Segment]
        var sOffset: CGFloat
        /// Под угловой деталью ветки и тени обрываются здесь: иначе их концы торчат из-за угла экрана.
        var clipFrom: CGFloat = -1e4
        var clipTo: CGFloat = 1e4
        /// Огни прямых участков горят только в этих пределах, дальше светит сам угол.
        var lampsFrom: CGFloat = -1e4
        var lampsTo: CGFloat = 1e4
    }

    struct CornerPiece: Equatable {
        var corner: Corner
        var frame: CGRect
        var anchor: CGPoint
        var angle: CGFloat
        var sBase: CGFloat
    }

    /// Запас окна под ореол, отсвет и тень.
    static let margin: CGFloat = 44
    static let dockGap: CGFloat = 9

    /// Полная толщина от кончика до кончика, pt.
    var thickness: CGFloat
    /// pt на px детали.
    var k: CGFloat
    /// Низ строки меню от нижнего края экрана.
    var topY: CGFloat
    var perimeter: CGFloat
    var overlap: CGFloat
    var cornerSize: CGFloat
    var strips: [Strip]
    var corners: [CornerPiece]

    static func make(display: DisplayInfo, dock: DockInfo, metrics: ModelMetrics, edges: Edges, thickness: Thickness) -> GarlandLayout {
        let f = display.frame, vis = display.visibleFrame
        let W = f.width, Hs = f.height
        // Толщина от короткой стороны: на повернутом мониторе гирлянда такая же, как до поворота.
        let F = (min(W, Hs) * thickness.fraction).rounded()
        let k = F / metrics.hOut
        // Тело в экране, за край уходят только кончики иголок.
        let ovTop = (0.08 * F).rounded(), ovSide = (0.04 * F).rounded(), ovBottom = (0.10 * F).rounded()
        let topY = Hs - display.menuBarHeight
        let arm = metrics.arm * k, ov = metrics.overlap * k
        let lenSide = topY
        let top = edges.top, bottom = edges.bottom
        let hasCorner = metrics.corner != nil

        // Под Dock гирлянда не идет. Углу нужно место: плечо детали и хотя бы кончик ветки после него.
        // Если Dock ближе, угла нет: вдоль Dock ветка кончается сама, а соседняя доходит до края экрана.
        let need = arm + 0.35 * F
        let dockH = vis.minY - f.minY
        let free = dock.side == 0 ? (W - dock.length) / 2 - dockGap : .infinity
        let freeSideTop = dock.side == 1 || dock.side == 2 ? f.minY + topY - vis.midY - dock.length / 2 - dockGap : .infinity
        let freeSideBottom = dock.side == 1 || dock.side == 2 ? vis.midY - f.minY - dock.length / 2 - dockGap : .infinity
        let leftDock = dock.side == 1, rightDock = dock.side == 2
        let bottomBlocked = free < need
        let cTL = top && hasCorner && !(leftDock && freeSideTop < need)
        let cTR = top && hasCorner && !(rightDock && freeSideTop < need)
        let cBL = bottom && hasCorner && !bottomBlocked && !(leftDock && freeSideBottom < need)
        let cBR = bottom && hasCorner && !bottomBlocked && !(rightDock && freeSideBottom < need)
        let topLen: CGFloat = top ? W : 0
        let bottomLen: CGFloat = bottom ? W : 0

        /// Отрезок между углами: from и to с заходом под плечо угла или за край экрана.
        func run(_ length: CGFloat, _ start: Bool, _ end: Bool) -> Segment {
            Segment(from: start ? arm - ov : -ov, to: end ? length - arm + ov : length + ov)
        }
        /// Пределы веток и огней у углов.
        func limit(_ s: inout Strip, _ start: Bool, _ end: Bool) {
            if start { s.clipFrom = arm * 0.5; s.lampsFrom = arm - ov * 0.6 }
            if end { s.clipTo = s.length - arm * 0.5; s.lampsTo = s.length - arm + ov * 0.6 }
        }
        /// Обрубки короче этого не рисуем: клочок хвои между Dock и краем экрана не похож на ветку.
        func keep(_ s: Segment, _ length: CGFloat, _ start: Bool, _ end: Bool) -> Bool {
            let room = min(s.to, length) - max(s.from, 0)
            return s.endAtStart && !end || s.endAtEnd && !start ? room >= 2.2 * F : room > 0
        }

        var strips: [Strip] = []
        func add(_ side: Side, frame: CGRect, center: CGPoint, angle: CGFloat, length: CGFloat, overhang: CGFloat,
                 segments: [Segment], sOffset: CGFloat, start: Bool, end: Bool) {
            let seg = segments.filter { keep($0, length, start, end) }
            guard !seg.isEmpty else { return }
            var s = Strip(side: side, frame: frame, center: center, angle: angle, length: length, overhang: overhang,
                          segments: seg, sOffset: sOffset)
            limit(&s, start, end)
            strips.append(s)
        }
        if top {
            let depth = F - ovTop + margin
            add(.top, frame: CGRect(x: f.minX, y: f.minY + topY - depth, width: W, height: depth),
                center: CGPoint(x: W / 2, y: depth + ovTop - (F + margin + ovTop) / 2),
                angle: 0, length: W, overhang: ovTop, segments: [run(W, cTL, cTR)], sOffset: 0, start: cTL, end: cTR)
        }
        let sideDepth = F - ovSide + margin
        do {    // правая: x полосы — расстояние от верха вниз
            var seg = [run(lenSide, cTR, cBR)]
            if bottomBlocked { seg[0].to = lenSide - dockH - dockGap; seg[0].endAtEnd = true }
            if rightDock { seg = dockSplit(seg[0], center: lenSide - (vis.midY - f.minY), dockLen: dock.length) }
            add(.right, frame: CGRect(x: f.maxX - sideDepth, y: f.minY, width: sideDepth, height: lenSide),
                center: CGPoint(x: sideDepth + ovSide - (F + margin + ovSide) / 2, y: lenSide / 2),
                angle: -.pi / 2, length: lenSide, overhang: ovSide, segments: seg, sOffset: topLen, start: cTR, end: cBR)
        }
        do {    // левая: x полосы — расстояние от низа вверх
            var seg = [run(lenSide, cBL, cTL)]
            if bottomBlocked { seg[0].from = dockH + dockGap; seg[0].endAtStart = true }
            if leftDock { seg = dockSplit(seg[0], center: vis.midY - f.minY, dockLen: dock.length) }
            add(.left, frame: CGRect(x: f.minX, y: f.minY, width: sideDepth, height: lenSide),
                center: CGPoint(x: -ovSide + (F + margin + ovSide) / 2, y: lenSide / 2),
                angle: .pi / 2, length: lenSide, overhang: ovSide, segments: seg,
                sOffset: topLen + lenSide + bottomLen, start: cBL, end: cTL)
        }
        if bottom, !bottomBlocked {    // x полосы — справа налево
            let depth = F - ovBottom + margin
            var seg = [run(W, cBR, cBL)]
            if dock.side == 0 { seg = dockSplit(seg[0], center: W - (vis.midX - f.minX), dockLen: dock.length) }
            add(.bottom, frame: CGRect(x: f.minX, y: f.minY, width: W, height: depth),
                center: CGPoint(x: W / 2, y: -ovBottom + (F + margin + ovBottom) / 2),
                angle: .pi, length: W, overhang: ovBottom, segments: seg, sOffset: topLen + lenSide, start: cBR, end: cBL)
        }

        var corners: [CornerPiece] = []
        let S = (metrics.corner ?? 0) * k
        if metrics.corner != nil {
            let pc = S + margin
            func add(_ c: Corner, x: CGFloat, y: CGFloat, anchor: CGPoint, angle: CGFloat, sBase: CGFloat) {
                corners.append(CornerPiece(corner: c, frame: CGRect(x: x, y: y, width: pc, height: pc), anchor: anchor, angle: angle, sBase: sBase))
            }
            if cTL {
                add(.topLeft, x: f.minX, y: f.minY + topY - pc, anchor: CGPoint(x: -ovSide, y: pc + ovTop), angle: 0, sBase: 0)
            }
            if cTR {
                add(.topRight, x: f.maxX - pc, y: f.minY + topY - pc, anchor: CGPoint(x: pc + ovSide, y: pc + ovTop), angle: -.pi / 2, sBase: topLen)
            }
            if cBR { add(.bottomRight, x: f.maxX - pc, y: f.minY, anchor: CGPoint(x: pc + ovSide, y: -ovBottom), angle: .pi, sBase: topLen + lenSide) }
            if cBL { add(.bottomLeft, x: f.minX, y: f.minY, anchor: CGPoint(x: -ovSide, y: -ovBottom), angle: .pi / 2, sBase: topLen + lenSide + bottomLen) }
        }
        return GarlandLayout(thickness: F, k: k, topY: topY, perimeter: topLen + 2 * lenSide + bottomLen, overlap: ov,
                             cornerSize: S, strips: strips, corners: corners)
    }

    /// Разрыв под Dock: сегмент делится на два, у Dock — естественные концы веток и зазор.
    static func dockSplit(_ s: Segment, center: CGFloat, dockLen: CGFloat) -> [Segment] {
        let a = center - dockLen / 2 - dockGap, b = center + dockLen / 2 + dockGap
        var out: [Segment] = []
        if a > s.from { out.append(Segment(from: s.from, to: a, endAtStart: s.endAtStart, endAtEnd: true)) }
        if b < s.to { out.append(Segment(from: b, to: s.to, endAtStart: true, endAtEnd: s.endAtEnd)) }
        return out
    }

    // MARK: укладка участков

    /// Одна деталь на полосе, от нижней к верхней. piece — номер прямого участка, nil — конец ветки.
    struct Placement: Equatable {
        var piece: Int?
        var x: CGFloat
        var width: CGFloat
        var height: CGFloat
        var flip = false
        /// Часть огней погашена, чтобы одинаковые участки отличались.
        var thinned = true
    }

    /// Доля конца ветки до сужения: дальше его накрывает следующий участок.
    static let endBody: CGFloat = 0.78

    /// Участки внахлест, следующий лежит сверху. Нахлест каждый раз разный, а среди прямых участков встречается
    /// конец ветки, накрытый соседом: так рисунок не повторяется через равные промежутки.
    static func weave(_ s: Segment, metrics m: ModelMetrics, k: CGFloat, thickness F: CGFloat, random: () -> Double) -> [Placement] {
        guard !m.strips.isEmpty else { return [] }
        let ov = m.overlap * k, endW = m.end * k
        var out: [Placement] = []
        func wave() -> CGFloat { F * CGFloat(0.96 + random() * 0.06) }      // легкая волна по толщине
        // Конец ветки у Dock в начале отрезка — единственное зеркало, лежит под первым участком.
        if s.endAtStart, endW > 0 { out.append(Placement(piece: nil, x: s.from, width: endW, height: F, flip: true, thinned: false)) }
        let first = s.endAtStart && endW > 0 ? s.from + endW - ov : s.from
        let last = s.endAtEnd && endW > 0 ? s.to - endW + ov : s.to
        guard last > first else {
            if s.endAtEnd, endW > 0 { out.append(Placement(piece: nil, x: s.to - endW, width: endW, height: F, thinned: false)) }
            return out
        }
        let plain = m.strips.count
        let kinds = plain + (endW > 0 && last - first > 3.2 * m.strips[0] * k ? 1 : 0)
        var run: [(piece: Int?, width: CGFloat, step: CGFloat)] = []
        var x = first, bag: [Int] = [], prev = -1
        while true {
            if bag.isEmpty {
                bag = Array(0..<kinds)
                for i in stride(from: bag.count - 1, to: 0, by: -1) { bag.swapAt(i, Int(random() * Double(i + 1))) }
                if bag.count > 1, bag.last == prev { bag.swapAt(0, bag.count - 1) }
            }
            var i = bag.removeLast()
            // хвост ветки должен уйти под соседа, поэтому последним на отрезке он не бывает
            if i >= plain, x + endW >= last { i = 0 }
            if i == prev, plain > 1 { i = (i + 1) % plain }
            prev = i
            let w = (i >= plain ? m.end : m.strips[i]) * k
            let step = (i >= plain ? w * endBody : w) - ov * CGFloat(1 + random() * 0.9)
            run.append((i >= plain ? nil : i, w, step))
            if x + w >= last { break }
            x += step
        }
        // Лишнее раздаем всем стыкам поровну: последний участок кончается точно на last, у каждого целы оба рваных края.
        let steps = run.dropLast().reduce(0) { $0 + $1.step }
        let fit = steps > 0 ? min(1, max(0, last - first - run[run.count - 1].width) / steps) : 1
        x = run.count == 1 && s.endAtEnd ? last - run[0].width : first
        for r in run {
            out.append(Placement(piece: r.piece, x: x, width: r.width, height: wave()))
            x += r.step * fit
        }
        if s.endAtEnd, endW > 0 { out.append(Placement(piece: nil, x: s.to - endW, width: endW, height: F, thinned: false)) }
        return out
    }

    // MARK: вырез камеры

    /// Края выреза от левого края экрана. Считаем по ширинам свободных областей: их положение macOS отдает
    /// в общих координатах, и на экране не в начале координат прямое сложение дало бы двойной сдвиг.
    static func notchSpan(_ d: DisplayInfo) -> ClosedRange<CGFloat>? {
        guard d.hasNotch, let l = d.notchLeft, let r = d.notchRight else { return nil }
        let a = l.width, b = d.frame.width - r.width
        return b - a > 40 ? a...b : nil
    }

    /// Точки огней вокруг выреза: вниз по левой кромке, дугой по низу, вверх по правой. Координаты окна с полем pad, ось y вверх.
    static func notchLamps(width: CGFloat, height: CGFloat, pad: CGFloat, offset: CGFloat = 5, step: CGFloat = 13) -> [CGPoint] {
        let xl = pad - offset, xr = pad + width + offset, yb = pad - offset, yt = pad + height
        let r = min(12, (xr - xl) / 2, yt - yb)
        let side = yt - yb - r, arc = .pi / 2 * r, low = xr - xl - 2 * r
        let len = 2 * side + 2 * arc + low
        let n = max(6, Int(len / step))
        return (0..<n).map { i in
            var d = (CGFloat(i) + 0.5) * len / CGFloat(n)
            if d < side { return CGPoint(x: xl, y: yt - d) }
            d -= side
            if d < arc { let t = d / r; return CGPoint(x: xl + r - r * cos(t), y: yb + r - r * sin(t)) }
            d -= arc
            if d < low { return CGPoint(x: xl + r + d, y: yb) }
            d -= low
            if d < arc { let t = d / r; return CGPoint(x: xr - r + r * sin(t), y: yb + r - r * cos(t)) }
            d -= arc
            return CGPoint(x: xr, y: yb + r + d)
        }
    }
}
