import AppKit
import QuartzCore

// Самопроверка отсвета без экрана: строит гирлянду главного экрана в окнах, которые
// не выводятся (политика .prohibited, orderFront не вызывается), запускает режим и 4 с снимает яркость огней
// и корзин отсвета. Отсвет должен идти за огнями: корреляция > 0,8, размах корзины ≤ 50%.
// Сборка: tools/selfcheck/run.sh
@MainActor func run() {
    let settings = Settings()
    let assets = Assets()
    guard let display = DisplayInfo.current().first else { print("нет экрана"); return }
    let g = ScreenGarland(display: display, dock: DockInfo.read(display: display), pieces: assets.pieces(for: "spruce"), settings: settings,
                          lightBackdrop: false, hostsSign: true, seed: 0)
    print("огни \(g.units.count), корзины отсвета \(g.glowBuckets.count), панели \(g.panels.count) (видимых \(g.panels.filter { $0.isVisible }.count))")
    var ok = true
    for mode in [BlinkMode.festive, .twinkle, .chase, .steady] {
        Blink.apply(key: g, mode: mode, speed: .normal, units: g.units, glows: g.glowBuckets, perimeter: g.perimeter, eco: false,
                    reduceMotion: false, ignite: false)
        var xs: [Double] = [], ys: [Double] = [], lo = 1.0, hi = 0.0
        let end = Date().addingTimeInterval(4)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            LightDriver.shared.tick()
            for b in g.glowBuckets.prefix(12) {
                let m = b.members.map { Double(g.units[$0].ember.opacity) }.reduce(0, +) / Double(max(1, b.members.count))
                xs.append(m); ys.append(Double(b.layer.opacity))
                lo = min(lo, Double(b.layer.opacity)); hi = max(hi, Double(b.layer.opacity))
            }
        }
        let n = Double(xs.count), mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        let cov = zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +)
        let vx = xs.map { ($0 - mx) * ($0 - mx) }.reduce(0, +), vy = ys.map { ($0 - my) * ($0 - my) }.reduce(0, +)
        let r = vx > 1e-9 && vy > 1e-9 ? cov / sqrt(vx * vy) : 1
        let line = String(format: "%@: отсвет %.2f…%.2f, огни в среднем %.2f, корреляция отсвета с огнями %.2f", mode.title, lo, hi, mx, r)
        print(line)
        if mode != .steady && r < 0.8 { ok = false }
        if lo < 0.45 { ok = false }
    }
    // «Уменьшить движение» → ровный свет
    Blink.apply(key: g, mode: .festive, speed: .normal, units: g.units, glows: g.glowBuckets, perimeter: g.perimeter, eco: false,
                reduceMotion: true, ignite: false)
    var spread = 0.0
    let end = Date().addingTimeInterval(2)
    var first: [Float]? = nil
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1)); LightDriver.shared.tick()
        let v = g.units.prefix(40).map { $0.ember.opacity }
        if let f = first { spread = max(spread, zip(f, v).map { Double(abs($0 - $1)) }.max() ?? 0) } else { first = v }
    }
    print(String(format: "«Уменьшить движение» при «Новогодней»: наибольшее изменение огня за 2 с %.3f (ровный свет — меньше 0,08)", spread))
    if spread > 0.08 { ok = false }
    print("default mode: \(BlinkMode.defaultMode.title); порядок: \(BlinkMode.ordered.map(\.title).joined(separator: ", "))")
    print(ok ? "ИТОГ: ок" : "ИТОГ: ЕСТЬ ЗАМЕЧАНИЯ")
    g.close()
}
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    run()
}
