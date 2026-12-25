import Foundation

/// Размеры деталей модели, от которых зависит раскладка, в px детали.
struct ModelMetrics: Equatable {
    var hOut: CGFloat
    var arm: CGFloat = 0
    var overlap: CGFloat = 120
    /// Сторона угловой детали; nil — у модели нет угла.
    var corner: CGFloat?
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
        var shadowFrom: CGFloat
        var shadowTo: CGFloat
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
        let F = (Hs * thickness.fraction).rounded()
        let k = F / metrics.hOut
        // Тело в экране, за край уходят только кончики иголок.
        let ovTop = (0.08 * F).rounded(), ovSide = (0.04 * F).rounded(), ovBottom = (0.10 * F).rounded()
        let topY = Hs - display.menuBarHeight
        let arm = metrics.arm * k, ov = metrics.overlap * k

        // Под Dock гирлянда не идет: если Dock внизу перекрывает угол, нижний угол убираем,
        // а боковая заканчивается естественным концом ветки над Dock.
        let dockH = vis.minY - f.minY
        let dx0 = W / 2 - dock.length / 2, dx1 = W / 2 + dock.length / 2
        let leftBlocked = dock.side == 0 && dx0 < F + margin
        let rightBlocked = dock.side == 0 && dx1 > W - F - margin
        let top = edges.top, bottom = edges.bottom
        let cBL = bottom && !leftBlocked, cBR = bottom && !rightBlocked
        let lenSide = topY
        let topLen: CGFloat = top ? W : 0
        let bottomLen: CGFloat = bottom ? W : 0
        let far: CGFloat = 1e4

        var strips: [Strip] = []
        if top {
            let depth = F - ovTop + margin
            strips.append(Strip(side: .top, frame: CGRect(x: f.minX, y: f.minY + topY - depth, width: W, height: depth),
                                center: CGPoint(x: W / 2, y: depth + ovTop - (F + margin + ovTop) / 2),
                                angle: 0, length: W, overhang: ovTop,
                                segments: [Segment(from: arm - ov, to: W - arm + ov)], sOffset: 0,
                                shadowFrom: arm * 0.7, shadowTo: W - arm * 0.7))
        }
        let sideDepth = F - ovSide + margin
        do {    // правая: x полосы — расстояние от верха вниз
            let start: CGFloat = top ? arm - ov : -ov
            var seg: [Segment]
            if cBR { seg = [Segment(from: start, to: lenSide - arm + ov)] }
            else if rightBlocked { seg = [Segment(from: start, to: lenSide - dockH - dockGap, endAtEnd: true)] }
            else { seg = [Segment(from: start, to: lenSide + ov)] }
            if dock.side == 2 { seg = dockSplit(seg[0], center: lenSide - (vis.midY - f.minY), dockLen: dock.length) }
            strips.append(Strip(side: .right, frame: CGRect(x: f.maxX - sideDepth, y: f.minY, width: sideDepth, height: lenSide),
                                center: CGPoint(x: sideDepth + ovSide - (F + margin + ovSide) / 2, y: lenSide / 2),
                                angle: -.pi / 2, length: lenSide, overhang: ovSide, segments: seg, sOffset: topLen,
                                shadowFrom: top ? arm * 0.7 : -far, shadowTo: cBR ? lenSide - arm * 0.7 : far))
        }
        do {    // левая: x полосы — расстояние от низа вверх
            let end: CGFloat = top ? lenSide - arm + ov : lenSide + ov
            var seg: [Segment]
            if cBL { seg = [Segment(from: arm - ov, to: end)] }
            else if leftBlocked { seg = [Segment(from: dockH + dockGap, to: end, endAtStart: true)] }
            else { seg = [Segment(from: -ov, to: end)] }
            if dock.side == 1 { seg = dockSplit(seg[0], center: vis.midY - f.minY, dockLen: dock.length) }
            strips.append(Strip(side: .left, frame: CGRect(x: f.minX, y: f.minY, width: sideDepth, height: lenSide),
                                center: CGPoint(x: -ovSide + (F + margin + ovSide) / 2, y: lenSide / 2),
                                angle: .pi / 2, length: lenSide, overhang: ovSide, segments: seg,
                                sOffset: topLen + lenSide + bottomLen,
                                shadowFrom: cBL ? arm * 0.7 : -far, shadowTo: top ? lenSide - arm * 0.7 : far))
        }
        if bottom {    // x полосы — справа налево
            let depth = F - ovBottom + margin
            var seg = [Segment(from: cBR ? arm - ov : -ov, to: cBL ? W - arm + ov : W + ov)]
            if dock.side == 0 { seg = dockSplit(seg[0], center: W - (vis.midX - f.minX), dockLen: dock.length) }
            if !seg.isEmpty {
                strips.append(Strip(side: .bottom, frame: CGRect(x: f.minX, y: f.minY, width: W, height: depth),
                                    center: CGPoint(x: W / 2, y: -ovBottom + (F + margin + ovBottom) / 2),
                                    angle: .pi, length: W, overhang: ovBottom, segments: seg, sOffset: topLen + lenSide,
                                    shadowFrom: cBR ? arm * 0.7 : -far, shadowTo: cBL ? W - arm * 0.7 : far))
            }
        }

        var corners: [CornerPiece] = []
        let S = (metrics.corner ?? 0) * k
        if metrics.corner != nil {
            let pc = S + margin
            func add(_ c: Corner, x: CGFloat, y: CGFloat, anchor: CGPoint, angle: CGFloat, sBase: CGFloat) {
                corners.append(CornerPiece(corner: c, frame: CGRect(x: x, y: y, width: pc, height: pc), anchor: anchor, angle: angle, sBase: sBase))
            }
            if top {
                add(.topLeft, x: f.minX, y: f.minY + topY - pc, anchor: CGPoint(x: -ovSide, y: pc + ovTop), angle: 0, sBase: 0)
                add(.topRight, x: f.maxX - pc, y: f.minY + topY - pc, anchor: CGPoint(x: pc + ovSide, y: pc + ovTop), angle: -.pi / 2, sBase: W)
            }
            if cBR { add(.bottomRight, x: f.maxX - pc, y: f.minY, anchor: CGPoint(x: pc + ovSide, y: -ovBottom), angle: .pi, sBase: W + lenSide) }
            if cBL { add(.bottomLeft, x: f.minX, y: f.minY, anchor: CGPoint(x: -ovSide, y: -ovBottom), angle: .pi / 2, sBase: W + lenSide + W) }
        }
        return GarlandLayout(thickness: F, k: k, topY: topY, perimeter: topLen + 2 * lenSide + bottomLen, overlap: ov,
                             cornerSize: S, strips: strips, corners: corners)
    }

    /// Разрыв под Dock: сегмент делится на два, у Dock — естественные концы веток и зазор.
    static func dockSplit(_ s: Segment, center: CGFloat, dockLen: CGFloat) -> [Segment] {
        let a = center - dockLen / 2 - dockGap, b = center + dockLen / 2 + dockGap
        var out: [Segment] = []
        if a > s.from + 60 { out.append(Segment(from: s.from, to: a, endAtStart: s.endAtStart, endAtEnd: true)) }
        if b < s.to - 60 { out.append(Segment(from: b, to: s.to, endAtStart: true, endAtEnd: s.endAtEnd)) }
        return out
    }
}
