import AppKit

// Кадры гирлянды в файл, без окон на экране: шесть моделей на искусственных экранах. На числах проверяется, что вдоль каждого
// края нет разрывов, середина экрана пустая, огни есть, а рисунок при повторной сборке тот же. Красоту эта проверка не судит.
var bad = 0
func check(_ name: String, _ ok: Bool, _ note: String = "") { print(ok ? "  ок    \(name)" : "  СБОЙ  \(name) \(note)"); if !ok { bad += 1 } }

struct Frame {
    let w: Int, h: Int
    let ctx: CGContext
    init(_ g: ScreenGarland) {
        let f = g.display.frame
        w = Int(f.width); h = Int(f.height)
        ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for p in g.panels {
            ctx.saveGState()
            ctx.clip(to: p.frame.offsetBy(dx: -f.minX, dy: -f.minY))
            ctx.translateBy(x: p.frame.minX - f.minX, y: p.frame.minY - f.minY)
            p.contentView!.layer!.render(in: ctx)
            ctx.restoreGState()
        }
    }
    var bytes: Data { Data(bytes: ctx.data!, count: w * h * 4) }
    /// Непрозрачность точки; y вверх, как в AppKit.
    func alpha(_ x: Int, _ y: Int) -> UInt8 { ctx.data!.load(fromByteOffset: ((h - 1 - y) * w + x) * 4 + 3, as: UInt8.self) }

    /// Самый длинный участок вдоль края, где в полосе глубиной depth нет ни одной плотной точки.
    func gap(from a: Int, to b: Int, depth: Range<Int>, point: (Int, Int) -> (Int, Int)) -> Int {
        var worst = 0, run = 0
        for s in a..<b {
            let covered = depth.contains { d in let (x, y) = point(s, d); return alpha(x, y) > 200 }
            run = covered ? 0 : run + 1
            worst = max(worst, run)
        }
        return worst
    }
    func save(_ path: String) {
        let out = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        out.setFillColor(CGColor(srgbRed: 0.07, green: 0.09, blue: 0.16, alpha: 1)); out.fill(all)
        out.draw(ctx.makeImage()!, in: all)
        try? NSBitmapImageRep(cgImage: out.makeImage()!).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

@MainActor func run(_ out: String) {
    let settings = Settings(), assets = Assets(), none = DockInfo()
    settings.edges = .all; settings.thickness = .medium
    func garland(_ d: DisplayInfo, _ model: String) -> ScreenGarland {
        ScreenGarland(display: d, dock: none, pieces: assets.pieces(for: model), settings: settings, lightBackdrop: false, hostsSign: false, seed: 0)
    }
    let displays = [Fake.display("вырез-1728x1117", 1728, 1117, scale: 1, main: true, safeTop: 32),
                    Fake.display("слева-1920x1080", x: -1920, y: 137, 1920, 1080, scale: 1),
                    Fake.display("вертикальный-1080x1920", x: 1728, y: -400, 1080, 1920, scale: 1)]
    check("моделей шесть", assets.models.count == 6)
    for m in assets.models {
        for (i, d) in displays.enumerated() {
            autoreleasepool {
                let g = garland(d, m.id), f = Frame(g), F = Int(g.layout.thickness), top = Int(g.layout.topY)
                let deep = Int(Double(F) * 0.1)..<Int(Double(F) * 0.7), limit = max(12, F / 8)
                let gaps = [("верх", f.gap(from: 0, to: f.w, depth: deep) { s, d in (s, top - 1 - d) }),
                            ("низ", f.gap(from: 0, to: f.w, depth: deep) { s, d in (s, d) }),
                            ("лево", f.gap(from: 0, to: top, depth: deep) { s, d in (d, s) }),
                            ("право", f.gap(from: 0, to: top, depth: deep) { s, d in (f.w - 1 - d, s) })]
                let worst = gaps.max { $0.1 < $1.1 }!
                check("\(m.id), \(d.id): разрывов нет", worst.1 <= limit, "\(worst.0): \(worst.1) pt при пределе \(limit)")
                // середина экрана остается чистой
                let edge = Int(g.layout.thickness * 1.25 + GarlandLayout.margin) + 2     // четверть толщины — ореол угловой детали
                var dirty = 0
                for y in stride(from: edge, to: top - edge, by: 3) { for x in stride(from: edge, to: f.w - edge, by: 3) where f.alpha(x, y) > 2 { dirty += 1 } }
                check("\(m.id), \(d.id): середина пустая", f.w > edge * 2 && dirty == 0, "закрашено точек \(dirty), отступ \(edge) pt")
                check("\(m.id), \(d.id): огни есть", g.units.count >= 40, "огней \(g.units.count)")
                check("\(m.id), \(d.id): окон на экране нет", g.panels.allSatisfy { !$0.isVisible })
                if i == 0 {
                    let again = garland(d, m.id)
                    check("\(m.id): повторная сборка дает тот же рисунок", Frame(again).bytes == f.bytes)
                    again.close()
                }
                if i == 0 {      // сама проверка должна замечать дырку: вырезаем кусок верхней ветки
                    f.save("\(out)/\(m.id)-\(d.id).png")
                    f.ctx.clear(CGRect(x: 800, y: top - F, width: limit + 8, height: F))
                    let cut = f.gap(from: 0, to: f.w, depth: deep) { s, d in (s, top - 1 - d) }
                    check("\(m.id): вырезанная дырка замечена", cut > limit, "нашла \(cut)")
                } else { f.save("\(out)/\(m.id)-\(d.id).png") }
                g.close()
            }
        }
    }
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    run(CommandLine.arguments[1])
    print(bad == 0 ? "ИТОГ: ок" : "ИТОГ: сбоев \(bad)")
    exit(bad == 0 ? 0 : 1)
}
