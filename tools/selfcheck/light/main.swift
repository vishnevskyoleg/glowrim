import AppKit
import QuartzCore

// Раскадровки и эталоны света: tools/selfcheck/light.sh папка. Окна создаются, но не показываются.
let out = URL(fileURLWithPath: CommandLine.arguments[1])

func png(_ name: String, _ w: Int, _ h: Int, _ draw: (CGContext) -> Void) {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    draw(ctx)
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

func label(_ ctx: CGContext, _ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.white]))
    ctx.textPosition = CGPoint(x: x, y: y); CTLineDraw(line, ctx)
}

@MainActor func storyboards() {
    var clock: CFTimeInterval = 100
    let d = LightDriver.shared
    d.now = { clock }
    let settings = Settings(), pieces = Assets().pieces(for: "spruce")
    func screen(_ w: CGFloat, _ h: CGFloat) -> ScreenGarland {
        let f = CGRect(x: 0, y: 0, width: w, height: h)
        let info = DisplayInfo(id: "\(w)", name: "", frame: f, visibleFrame: CGRect(x: 0, y: 0, width: w, height: h - 25), scale: 1, safeTop: 0, isBuiltin: false, isMain: true)
        return ScreenGarland(display: info, dock: DockInfo(), pieces: pieces, settings: settings, lightBackdrop: false, hostsSign: false, seed: 0)
    }
    let g = screen(1728, 1117), g2 = screen(2560, 1440)
    let P = Double(g.perimeter)
    print("огней \(g.units.count) и \(g2.units.count)")
    // шаг кадров подобран под темп режима
    let step: [BlinkMode: Double] = [.steady: 1, .breathe: 0.5, .chase: 1, .twinkle: 0.4, .wave: 0.5, .sparks: 0.4, .candle: 0.4, .festive: 0.2]
    let starts: [Double] = [0, 16, 30, 48, 61, 78]          // начала шести программ «Новогодней»
    for mode in BlinkMode.ordered {
        for s in [g, g2] {
            Blink.apply(key: s, mode: mode, speed: .normal, units: s.units, glows: s.glowBuckets, perimeter: s.perimeter, eco: false, reduceMotion: false, ignite: false)
        }
        let t0 = clock, k: CGFloat = 0.25, w = 1728 * k, h = 1117 * k + 20
        let rows = mode == .festive ? 6 : 2, cols = 4
        png("кадры-\(mode.rawValue)-\(mode).png", Int(w) * cols, Int(h) * rows) { ctx in
            for i in 0..<(rows * cols) {
                let t = mode == .festive ? starts[i / cols] + 1 + Double(i % cols) * step[mode]! : 1 + Double(i) * step[mode]!
                clock = t0 + t; d.tick()
                ctx.saveGState()
                ctx.translateBy(x: CGFloat(i % cols) * w, y: CGFloat(rows - 1 - i / cols) * h)
                label(ctx, String(format: "%@ · %.1f с", mode.title, t), 60, h / 2)
                ctx.clip(to: CGRect(x: 0, y: 0, width: w - 4, height: h - 20))
                ctx.scaleBy(x: k, y: k)
                for p in g.panels {
                    ctx.saveGState(); ctx.translateBy(x: p.frame.minX, y: p.frame.minY)
                    p.contentView!.layer!.render(in: ctx); ctx.restoreGState()
                }
                ctx.restoreGState()
            }
        }
        // карта «периметр × время»: слева направо путь по часовой стрелке, сверху вниз 15 кадров в секунду; ниже второй экран
        let seconds = mode == .festive ? 93.0 : 24.0, frames = Int(seconds * 15), cw = 900
        png("карта-\(mode.rawValue)-\(mode).png", cw * 2 + 20, frames) { ctx in
            for f in 0..<frames {
                clock = t0 + Double(f) / 15; d.tick()
                for (n, s) in [g, g2].enumerated() {
                    for u in s.units {
                        let v = CGFloat(u.ember.opacity)
                        ctx.setFillColor(CGColor(srgbRed: v, green: v * 0.8, blue: v * 0.45, alpha: 1))
                        ctx.fill(CGRect(x: CGFloat(n * (cw + 20)) + CGFloat(Blink.along(u.s, Double(s.perimeter))) * CGFloat(cw), y: CGFloat(frames - 1 - f), width: 3, height: 1))
                    }
                }
            }
        }
    }
    _ = P
    d.remove(key: g); d.remove(key: g2); g.close(); g2.close()
}

/// Эталоны: входные данные огней и яркость в заданные моменты от начала режима. Без разброса g и ползунка яркости.
func references() {
    let perimeters: [Double] = [5626, 7950]
    let units = (0..<24).map { i -> (Double, Int, Double, Int) in       // доля периметра, семья, j, канал
        var r = SplitMix(seed: UInt64(i + 1)); let a = r.next()
        return (Double(i) / 24 + a / 48, 1000 + i / 3 * 17, r.next(), i % 4)
    }
    var times: [Double] = []
    for i in 0..<20 { times.append(Double(i) * 0.31 + 0.2) }
    for i in 0..<20 { times.append(Double(i) * 4.63 + 7) }
    func round4(_ x: Double) -> Double { (x * 10000).rounded() / 10000 }
    var modes: [[String: Any]] = []
    for mode in BlinkMode.ordered { for speed in Speed.allCases { for P in perimeters {
        let prog = Blink.program(mode, speed)
        let picks = units.map { u in prog.pick(LightUnit(core: CALayer(), ember: CALayer(), s: CGFloat(u.0 * P), family: u.1, j: u.2, g: 1, ch: u.3), P) }
        modes.append(["mode": "\(mode)", "speed": speed.factor, "perimeter": P,
                      "curve": picks.map(\.0), "phase": picks.map { round4($0.1) }, "period": picks.map { round4(prog.curves[$0.0].period) },
                      "brightness": times.map { t in picks.map { round4(Double(prog.curves[$0.0].value(t / prog.curves[$0.0].period - $0.1))) } }])
    } } }
    let doc: [String: Any] = ["units": units.map { ["along": $0.0, "family": $0.1, "j": $0.2, "ch": $0.3] as [String: Any] }, "times": times.map(round4), "cases": modes]
    try! JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys]).write(to: out.appendingPathComponent("эталоны-света.json"))
    print("эталоны: \(modes.count) наборов по \(units.count) огня и \(times.count) моментов")
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    references(); storyboards()
}
