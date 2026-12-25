import QuartzCore

/// Искусственная гирлянда: огни через 26 pt по всему периметру, без окон.
struct FakeLights {
    let units: [LightUnit]
    let perimeter: CGFloat
    let key = NSObject()

    init(_ w: CGFloat, _ h: CGFloat, step: CGFloat = 26) {
        perimeter = 2 * (w + h)
        var r = SplitMix(seed: 5), out: [LightUnit] = [], s: CGFloat = 0
        while s < perimeter - 1 {
            out.append(LightUnit(core: CALayer(), ember: CALayer(), s: s, family: 1000 + out.count / 5, j: r.next(), g: 1, ch: out.count % 4))
            s += step
        }
        units = out
    }
    var glow: [Float] { units.map { $0.ember.opacity } }
    func apply(_ mode: BlinkMode, _ speed: Speed = .normal, reduce: Bool = false, ignite: Bool = false, eco: Bool = false) {
        Blink.apply(key: key, mode: mode, speed: speed, units: units, glows: [], perimeter: perimeter, eco: eco, reduceMotion: reduce, ignite: ignite)
    }
}

/// Вспышка по WCAG 2.3.1: пара противоположных перепадов яркости от 10%, темная сторона ниже 0,8.
/// Возвращает наибольшее число вспышек в любом окне длиной в секунду.
func flashesPerSecond(_ v: [Float], fps: Double) -> Int {
    var turns: [Int] = [], dir = 0, hi = v[0], lo = v[0]
    for (i, x) in v.enumerated() {
        hi = max(hi, x); lo = min(lo, x)
        if dir >= 0, hi - x >= 0.1, x < 0.8 { turns.append(i); dir = -1; lo = x } else
        if dir <= 0, x - lo >= 0.1, lo < 0.8 { turns.append(i); dir = 1; hi = x }
    }
    var best = 0, a = 0
    for b in turns.indices {
        while Double(turns[b] - turns[a]) >= fps { a += 1 }
        best = max(best, (b - a + 1) / 2)
    }
    return best
}

@MainActor func lightChecks() {
    Check.group("Свет")
    let d = LightDriver.shared
    var clock: CFTimeInterval = 5000
    d.now = { clock }
    defer { d.now = CACurrentMediaTime }
    func run(_ seconds: Double, _ each: () -> Void = {}) { for _ in 0..<Int((seconds * 15).rounded()) { clock += 1 / 15.0; d.tick(); each() } }
    func jump(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).map { abs($0 - $1) }.max() ?? 0 }

    // вспышки: каждый огонь и вся рамка, все режимы и скорости, полный цикл
    let set = FakeLights(1728, 1085, step: 52)
    for mode in BlinkMode.ordered {
        for speed in Speed.allCases {
            let prog = Blink.program(mode, speed)
            let seconds = min(150, prog.curves.map(\.period).max()! + 2)
            var worst = 0
            for c in prog.curves { worst = max(worst, flashesPerSecond((0..<Int(seconds * 15)).map { c.value(Double($0) / 15 / c.period) }, fps: 15)) }
            let picks = set.units.map { prog.pick($0, Double(set.perimeter)) }
            let frame = (0..<Int(seconds * 15)).map { i -> Float in
                picks.reduce(Float(0)) { $0 + prog.curves[$1.0].value(Double(i) / 15 / prog.curves[$1.0].period - $1.1) } / Float(picks.count)
            }
            let all = flashesPerSecond(frame, fps: 15)
            Check.ok("\(mode.title), \(speed.title): вспышек в секунду на огонь \(worst), на рамку \(all), предел 3", worst <= 3 && all <= 3)
            Check.ok("\(mode.title), \(speed.title): цикл замкнут", prog.curves.allSatisfy { $0.values.first == $0.values.last && $0.values.allSatisfy { $0 >= 0 && $0 <= 1 } })
        }
    }

    // периметр замыкается без шва, экраны идут в такт
    let screens: [(CGFloat, CGFloat)] = [(1728, 1085), (1280, 775), (1920, 1055), (2560, 1415), (1440, 2535), (5120, 1415), (3840, 2135)]
    for mode in [BlinkMode.breathe, .wave, .chase, .festive] {
        let prog = Blink.program(mode, .normal)
        func at(_ s: CGFloat, _ P: Double, _ t: Double) -> Float {
            let (i, ph) = prog.pick(LightUnit(core: CALayer(), ember: CALayer(), s: s, family: 1, j: 0.5, g: 1, ch: 1), P)
            return prog.curves[i].value(t / prog.curves[i].period - ph)
        }
        for (w, h) in screens {
            let P = Double(2 * (w + h))
            var seam: Float = 0, apart: Float = 0
            for k in 0..<400 {
                let t = Double(k) * 0.237
                seam = max(seam, abs(at(0.01, P, t) - at(-0.01, P, t)))
                apart = max(apart, abs(at(0.01, P, t) - at(0.01, 5626, t)))
            }
            // «Новогодняя» идет ступенями по 1/16 волны, соседние ступени отличаются всегда
            if mode != .festive { Check.ok("\(mode.title) \(Int(w))×\(Int(h)): нет шва у начала периметра, \(seam)", seam < 0.02) }
            Check.ok("\(mode.title) \(Int(w))×\(Int(h)): в такт с первым экраном, \(apart)", apart < 0.02)
        }
    }

    d.paused = false
    for mode in BlinkMode.ordered {
        // пересборка окон: те же огни в новых слоях продолжают с того же места
        let a = FakeLights(1728, 1085), b = FakeLights(1728, 1085)
        a.apply(mode); run(37)
        let before = a.glow
        b.apply(mode); d.remove(key: a.key)
        Check.ok("\(mode.title): пересборка без скачка, \(jump(before, b.glow))", jump(before, b.glow) < 0.01)
        // питание от батареи меняет частоту, а не яркость
        b.apply(mode, eco: true)
        Check.ok("\(mode.title): переход на батарею без скачка", jump(before, b.glow) < 0.01)
        // смена режима: за кадр яркость не прыгает больше, чем позволяет переход 0,4 с
        let next: BlinkMode = mode == .festive ? .breathe : .festive
        let start = b.glow
        b.apply(next)
        Check.ok("\(mode.title) → \(next.title): первый кадр равен последнему", jump(start, b.glow) < 0.01)
        var last = b.glow, worst: Float = 0
        run(0.2) { worst = max(worst, jump(last, b.glow)); last = b.glow }
        Check.ok("\(mode.title) → \(next.title): переход плавный, \(worst)", worst < 0.4)
        d.remove(key: b.key)
    }

    // другая скорость сохраняет место в цикле: комета продолжает с того же огня
    for mode in [BlinkMode.chase, .wave, .breathe] {
        let a = FakeLights(1728, 1085)
        a.apply(mode); run(41.4); a.apply(mode, .fast); run(0.6)
        let slow = Blink.program(mode, .normal).curves[0].period, fast = Blink.program(mode, .fast)
        let want = a.units.map { u -> Float in
            let (i, ph) = fast.pick(u, Double(a.perimeter))
            return fast.curves[i].value(41.4 / slow + 0.6 / fast.curves[i].period - ph)
        }
        Check.ok("\(mode.title): другая скорость не сдвигает огни, \(jump(a.glow, want))", jump(a.glow, want) < 0.02)
        d.remove(key: a.key)
        a.apply(.steady); d.remove(key: a.key)      // следующий режим начинается со своего нуля
    }

    // выключатель: гашение волной работает и после смены режима; показ клавишами возвращает свет
    let g = FakeLights(1728, 1085)
    g.apply(.festive); run(1); g.apply(.steady); run(1)
    d.fadeOut(key: g.key); run(0.6)
    Check.ok("гашение волной после смены режима: начало погасло, конец горит", g.glow.first! < 0.01 && g.glow.last! > 0.9)
    run(1.2)
    Check.ok("гашение: погасли все", g.glow.max()! < 0.01)
    d.hide(key: g.key); d.paused = true; clock += 60; d.paused = false; d.show(key: g.key); run(0.5)
    Check.ok("показ клавишами после выключателя: огни горят", g.glow.min()! > 0.9)
    // показ посреди гашения
    d.fadeOut(key: g.key); run(0.6); let mid = g.glow; d.show(key: g.key)
    Check.ok("показ посреди гашения: без скачка", jump(mid, g.glow) < 0.01)
    run(0.5); Check.ok("показ посреди гашения: огни горят", g.glow.min()! > 0.9)
    // зажигание волной
    g.apply(.steady, ignite: true); run(1.4)
    Check.ok("зажигание волной: начало горит, конец темный", g.glow.first! > 0.9 && g.glow.last! < 0.01)
    g.apply(.steady, eco: true); run(0.1)
    Check.ok("смена питания во время зажигания: без вспышки", g.glow.last! < 0.3)
    run(2); Check.ok("после зажигания горят все", g.glow.min()! > 0.9)

    // спрятанный экран не считается, остальные идут; после возврата он в такт
    let one = FakeLights(1728, 1085), two = FakeLights(1728, 1085)
    d.remove(key: g.key)
    one.apply(.chase); two.apply(.chase); run(3); d.hide(key: two.key)
    let frozen = two.glow; run(2)
    Check.ok("спрятанный экран не считается", two.glow == frozen && one.glow != frozen)
    two.apply(.wave); one.apply(.wave)
    Check.ok("спрятанный экран: смена режима его не будит", two.glow == frozen)
    run(1); d.show(key: two.key); run(0.1)
    Check.ok("экран вернулся в такт с соседним", jump(one.glow, two.glow) < 0.01)
    d.remove(key: two.key)

    // сон: часы ушли вперед, значения в пределах; «Новогодняя» через 10 минут мягче и остается такой после пересборки
    one.apply(.festive); clock += 8 * 3600; run(1)
    Check.ok("после долгого перерыва яркость в пределах", one.glow.allSatisfy { $0 >= 0 && $0 <= 1 })
    var low: Float = 1; run(10) { low = min(low, one.glow.min()!) }
    Check.ok("«Новогодняя» через 10 минут не темнее 0,5: \(low)", low >= 0.5)
    let three = FakeLights(1728, 1085); three.apply(.festive); d.remove(key: one.key)
    low = 1; run(10) { low = min(low, three.glow.min()!) }
    Check.ok("пересборка не возвращает яркие вспышки", low >= 0.5)

    // «Уменьшить движение»: огни неподвижны, таймер остановлен, зажигание и гашение без бегущей волны
    three.apply(.festive, reduce: true); run(1)
    let still = three.glow; run(5)
    Check.ok("«Уменьшить движение»: огни неподвижны", three.glow == still && still.min()! > 0.9)
    Check.ok("«Уменьшить движение»: таймер не работает", !d.isTicking)
    d.fadeOut(key: three.key); Check.ok("«Уменьшить движение»: гашение будит таймер", d.isTicking); run(0.1)
    Check.ok("«Уменьшить движение»: гаснут все вместе", three.glow.max()! - three.glow.min()! < 0.01)
    three.apply(.festive); Check.ok("«Уменьшить движение» выключили: таймер идет", d.isTicking)
    d.remove(key: three.key)
    Check.ok("без гирлянд таймер не работает", !d.isTicking)
}
