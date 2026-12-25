import Foundation

@MainActor func layoutChecks() {
    Check.group("Раскладка")
    let assets = Assets()
    let models = assets.models.map { m in
        (m.id, ModelMetrics(hOut: CGFloat(assets.hOut), arm: CGFloat(m.corner?.arm ?? 0), overlap: CGFloat(m.strips[0].overlap ?? 0),
                            corner: m.corner.map { CGFloat($0.width) }, strips: m.strips.map { CGFloat($0.width) }, end: CGFloat(m.end?.width ?? 0)))
    }
    let metrics = models[0].1
    func dock(_ side: Int, _ length: CGFloat) -> DockInfo { DockInfo(side: side, length: length) }
    func screen(_ w: CGFloat, _ h: CGFloat, side: Int = -1, x: CGFloat = 0, y: CGFloat = 0) -> DisplayInfo {
        var d = Fake.display("s", x: x, y: y, w, h, scale: 1, dock: side == 0 ? 70 : 0)
        if side == 1 { d.visibleFrame.origin.x += 70; d.visibleFrame.size.width -= 70 }
        if side == 2 { d.visibleFrame.size.width -= 70 }
        return d
    }

    let d = screen(1920, 1080, x: -1920, y: 40)
    let l = GarlandLayout.make(display: d, dock: DockInfo(), metrics: metrics, edges: .all, thickness: .medium)
    Check.equal("четыре края", l.strips.map(\.side), [.top, .right, .left, .bottom])
    Check.equal("четыре угла", l.corners.count, 4)
    Check.ok("окна внутри своего экрана", (l.strips.map(\.frame) + l.corners.map(\.frame)).allSatisfy { d.frame.contains($0) })
    Check.equal("поворот монитора не меняет толщину", GarlandLayout.make(display: screen(1080, 1920), dock: DockInfo(), metrics: metrics,
                                                                         edges: .all, thickness: .medium).thickness, l.thickness)

    // Периметр замкнут: каждый край продолжает предыдущий, углы стоят на стыках.
    for e in Edges.allCases {
        let g = GarlandLayout.make(display: d, dock: DockInfo(), metrics: metrics, edges: e, thickness: .medium)
        var s: CGFloat = 0
        for side in [GarlandLayout.Side.top, .right, .bottom, .left] {
            guard let st = g.strips.first(where: { $0.side == side }) else { continue }
            Check.ok("\(e) \(side): начало продолжает предыдущий край", abs(st.sOffset - s) < 0.01)
            s += st.length
        }
        Check.ok("\(e): периметр равен сумме краев", abs(s - g.perimeter) < 0.01)
        Check.ok("\(e): углы внутри периметра", g.corners.allSatisfy { $0.sBase >= 0 && $0.sBase <= g.perimeter })
    }

    // Dock: угол есть, только если рядом помещается плечо; обрубков нет.
    for (w, h) in [(1280.0, 800.0), (1470, 956), (1728, 1117), (1920, 1080), (2560, 1440), (3840, 2160), (1080, 1920), (3440, 1440)] {
        for side in 0...2 {
            for part in stride(from: 0.2, through: 0.98, by: 0.06) {
                let along = side == 0 ? w : h
                let s = screen(w, h, side: side), len = along * part
                for t in Thickness.allCases {
                    let g = GarlandLayout.make(display: s, dock: dock(side, len), metrics: metrics, edges: .all, thickness: t)
                    let name = "\(Int(w))×\(Int(h)) Dock \(side) \(Int(len)) \(t)"
                    let dockSide: GarlandLayout.Side = [.bottom, .left, .right][side]
                    let mid = side == 0 ? s.visibleFrame.midX : s.visibleFrame.midY
                    for st in g.strips where st.side == dockSide {
                        for seg in st.segments {
                            // отрезок в координатах экрана: у низа и правого края ось идет обратно
                            let back = st.side != .left
                            let lo = back ? st.length - seg.to : seg.from, hi = back ? st.length - seg.from : seg.to
                            Check.ok("\(name): ветки не под Dock", hi <= mid - len / 2 || lo >= mid + len / 2)
                            // ветка у Dock вместе с углом, от которого идет: длина от края экрана
                            let low = hi <= mid
                            Check.ok("\(name): нет обрубка", low ? hi >= 1.9 * g.thickness : along - lo >= 1.9 * g.thickness)
                        }
                    }
                    for c in g.corners {
                        let ends = g.strips.filter { ($0.frame.minX == c.frame.minX || $0.frame.maxX == c.frame.maxX)
                            && ($0.frame.minY == c.frame.minY || $0.frame.maxY == c.frame.maxY) }
                        Check.ok("\(name): у угла \(c.corner) обе ветки", ends.count >= 2)
                    }
                }
            }
        }
    }

    Check.group("Укладка веток")
    for (id, m) in models {
        for length in stride(from: 300.0, through: 4000, by: 137) {
            for ends in [(false, false), (true, false), (false, true)] {
                var rng = SplitMix(seed: UInt64(length) &+ 5)
                let F: CGFloat = 130, k = F / m.hOut, ov = m.overlap * k
                let seg = GarlandLayout.Segment(from: 100, to: 100 + length, endAtStart: ends.0, endAtEnd: ends.1)
                let run = GarlandLayout.weave(seg, metrics: m, k: k, thickness: F, random: { rng.next() })
                let name = "\(id) \(Int(length)) \(ends)"
                Check.ok("\(name): есть что рисовать", !run.isEmpty)
                Check.ok("\(name): начинается у начала", run.map(\.x).min()! <= seg.from + 0.01)
                Check.ok("\(name): доходит до конца", run.map { $0.x + $0.width }.max()! >= seg.to - 0.01)
                if ends.1 { Check.ok("\(name): не лезет под Dock", run.allSatisfy { $0.x + $0.width <= seg.to + 0.01 }) }
                if ends.0 { Check.ok("\(name): не лезет под Dock", run.allSatisfy { $0.x >= seg.from - 0.01 }) }
                for (a, b) in zip(run, run.dropFirst()) {
                    // у хвоста, накрытого соседом, отсчет от места, где ветка начинает сужаться
                    let tail = a.piece == nil && !a.flip
                    let end = a.x + a.width * (tail ? GarlandLayout.endBody : 1)
                    Check.ok("\(name): стык без просвета", end - b.x >= ov - 0.01)
                }
                let plain = run.filter(\.thinned).map(\.piece)
                Check.ok("\(name): одинаковые участки не стоят подряд", zip(plain, plain.dropFirst()).allSatisfy { $0 != $1 })
            }
        }
    }

    Check.group("Вырез")
    var mac = Fake.display("mac", x: 2560, y: -300, 1512, 982, safeTop: 32)
    mac.notchLeft = CGRect(x: 2560, y: 650, width: 663, height: 32)
    mac.notchRight = CGRect(x: 2560 + 849, y: 650, width: 663, height: 32)
    Check.equal("края выреза на экране не в начале координат", GarlandLayout.notchSpan(mac), 663...849)
    Check.equal("без выреза огней нет", GarlandLayout.notchSpan(d), nil)
    let lamps = GarlandLayout.notchLamps(width: 186, height: 32, pad: 26)
    let hole = CGRect(x: 26, y: 26, width: 186, height: 32)
    Check.ok("огни не заходят на вырез", lamps.allSatisfy { !hole.insetBy(dx: 1, dy: 1).contains($0) })
    let gaps = zip(lamps, lamps.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
    Check.ok("ровный шаг огней", gaps.max()! - gaps.min()! < 1.5)
}
