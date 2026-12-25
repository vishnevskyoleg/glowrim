import Foundation
import QuartzCore

/// Мигание огней.
/// - Яркость L(t) запекается заранее с инерцией накала (разгорание 60 мс, остывание 160 мс) в
///   CAKeyframeAnimation (~24 точки/с) — анимации живут в render server, приложение не просыпается.
/// - Два слоя на диод: ядро = L^1,6 (белое уходит быстро), тело = L^0,6 (оранжевое тлеет) — «лампа остывает».
/// - Фаза — от положения на периметре (бегущий огонь и волна реально едут по кругу) или от «семьи» соседних диодов.
/// - Ограничения: ≤ 2 перепадов в секунду на диод (WCAG 2.3.1 — 3), разгорание ≥ 0,07 с, затухание ≥ 0,35 с.
enum Blink {
    struct Curve { let values: [Double]; let period: Double }

    static func bake(period: Double, attack: Double = 0.06, decay: Double = 0.16, rate: Double = 24,
                     target: (Double) -> Double) -> Curve {
        let dt = 1.0 / 240, n = max(2, Int(period / dt))
        var L = target(0)
        var out: [Double] = []
        let every = max(1, Int(240 / rate))
        for pass in 0..<2 {                       // второй проход — цикл замыкается без скачка
            for i in 0..<n {
                let T = target(Double(i) * dt)
                let tau = T > L ? attack : decay
                L += (T - L) * (1 - exp(-dt / tau))
                if pass == 1, i % every == 0 { out.append(L) }
            }
        }
        out.append(out[0])
        return Curve(values: out, period: period)
    }

    static func apply(key: AnyObject, mode: BlinkMode, speed: Speed, units: [LightUnit], glows: [ScreenGarland.GlowBucket], perimeter: CGFloat, eco: Bool,
                      reduceMotion: Bool, ignite: Bool) {
        let sp = speed.factor
        if UserDefaults.standard.bool(forKey: "testNoAnim") { LightDriver.shared.remove(key: key); return }
        let fpsOverride = Float(UserDefaults.standard.integer(forKey: "testFps"))
        let fps: Float = fpsOverride > 0 ? fpsOverride : (eco ? 10 : 15)
        // «Уменьшить движение»: ровный свет, без пульсации всей рамки
        let mode = reduceMotion ? .steady : mode
        let P = Double(max(perimeter, 1))

        // наборы кривых
        var curves: [Curve] = []
        var pick: (LightUnit, inout SplitMix) -> (Int, Double) = { _, _ in (0, 0) }   // индекс кривой и фаза 0…1
        switch mode {
        case .steady:
            // лампа слегка «живет»: 0,94–1,0, свой период 5–9 с
            for i in 0..<6 {
                let per = 5.0 + Double(i) * 0.8
                curves.append(bake(period: per, rate: 8) { t in 1 - 0.06 * (0.5 - 0.5 * cos(2 * .pi * t / per)) })
            }
            pick = { u, r in (Int(u.j * 6) % 6, r.next()) }
        case .breathe:
            let per = (reduceMotion ? 8.0 : 4.0) * sp
            let lo = reduceMotion ? 0.62 : 0.42
            curves.append(bake(period: per, rate: 12) { t in
                let x = t / per
                let inh = 1.6 / 4, top = 1.85 / 4, exh = 3.75 / 4
                func ease(_ v: Double) -> Double { v * v * (3 - 2 * v) }
                if x < inh { return lo + (1 - lo) * ease(x / inh) }
                if x < top { return 1 }
                if x < exh { return 1 - (1 - lo) * ease((x - top) / (exh - top)) }
                return lo
            })
            pick = { u, r in (0, 0.15 * Double(u.s) / P + (r.next() - 0.5) * 0.08) }
        case .chase:
            // кометы: λ = P/n (целое число комет); 3–4 кометы длиной ~350 pt на периметр, 160 pt/с
            // (при 240 на 15 кадрах в секунду голова прыгает по 16 pt); база 0,42 — гирлянда не гаснет
            let n = min(4, max(3, Int((P / 1500).rounded())))
            let lambda = P / Double(n)
            let per = lambda / (160 / sp)
            let headFrac = 350.0 / lambda
            curves.append(bake(period: per, attack: 0.05, decay: 0.18) { t in
                let x = (t / per) / headFrac            // 0…1 — проходит комета: яркая голова, затухающий хвост
                return x < 1 ? 1.0 - 0.5 * x : 0.42
            })
            pick = { u, r in (0, Double(u.s) / lambda + (r.next() - 0.5) * 0.06) }
        case .wave:
            let n = max(2, Int((P / 950).rounded()))
            let lambda = P / Double(n)
            let per = 4.0 * sp
            curves.append(bake(period: per, rate: 16) { t in
                let S = 0.5 - 0.5 * cos(2 * .pi * t / per)
                return 0.42 + 0.58 * pow(S, 1.5)
            })
            pick = { u, _ in (0, Double(u.s) / lambda) }
        case .twinkle:
            // семьи: база 0,80; провалы (65%) до 0,25–0,40 и вспышки (35%) до 1,0; ≥ 24 последовательностей
            for i in 0..<24 {
                let len = [23.0, 29, 31, 37][i % 4] * sp
                var r = SplitMix(seed: UInt64(1000 + i * 7919))
                var events: [(Double, Double, Double)] = []   // начало, длительность, уровень
                var t = r.next() * 3
                while t < len - 1 {
                    // заметно с метра: провал глубокий и длится 0,3–0,7 с, события в среднем раз в ~2 с
                    let dip = r.next() < 0.75
                    let dur = dip ? 0.5 + r.next() * 0.6 : 0.18
                    events.append((t, dur, dip ? 0.38 + r.next() * 0.07 : 1.0))
                    t += max(0.6, -log(1 - r.next() * 0.999) * 1.1 * sp) + dur
                }
                curves.append(bake(period: len, attack: 0.05, decay: 0.09) { x in
                    for e in events where x >= e.0 && x < e.0 + e.1 { return e.2 }
                    return 0.88
                })
            }
            pick = { u, _ in (abs(u.family &* 2654435761) % 24, (Double(abs(u.family)) * 0.618).truncatingRemainder(dividingBy: 1) + u.j * 0.09 / 30) }
        case .sparks:
            // ровный свет 0,72 + редкие короткие искры; на весь периметр ~2,5 искры/с
            for i in 0..<16 {
                let len = 14.0 * sp
                var r = SplitMix(seed: UInt64(5000 + i * 104729))
                let at = r.next() * (len - 2)
                curves.append(bake(period: len, attack: 0.03, decay: 0.12, rate: 20) { x in
                    if x >= at && x < at + 0.30 { return 1.0 }
                    return 0.55 + 0.03 * sin(2 * .pi * x / 7.3)
                })
            }
            pick = { u, r in (Int(r.next() * 16) % 16, r.next()) }
        case .candle:
            for i in 0..<24 {
                let len = 23.0 * sp
                var r = SplitMix(seed: UInt64(9000 + i * 31337))
                let p1 = r.next() * 6.28, p2 = r.next() * 6.28, p3 = r.next() * 6.28
                let draft = r.next() * (len / 3)
                curves.append(bake(period: len, attack: 0.08, decay: 0.25, rate: 16) { x in
                    var v = 0.70 + 0.22 * sin(2 * .pi * x / (2.3 * sp) + p1) + 0.08 * sin(2 * .pi * x / (0.83 * sp) + p2)
                        + 0.03 * sin(2 * .pi * x / (0.41 * sp) + p3)
                    // «сквозняк»: пламя приседает на 0,4 с
                    for k in 0..<3 { let d = draft + Double(k) * len / 3; if x >= d.truncatingRemainder(dividingBy: len) && x < d.truncatingRemainder(dividingBy: len) + 0.6 { v = 0.40 } }
                    return v
                })
            }
            pick = { u, _ in (abs(u.family &* 2654435761) % 24, 0) }
        case .festive, .shuffle:
            // «Новогодняя»: как настоящая гирлянда с контроллером — 4 канала через один вдоль провода,
            // шесть программ сменяют друг друга сами (12–20 с каждая). Погасший канал 10%, горящий 100%,
            // фронты ~100 мс, не чаще 3 переключений в секунду на огонь. Вся гирлянда синхронна.
            let progs: [(Double, Int)] = [(16, 0), (14, 1), (18, 2), (13, 3), (17, 4), (15, 5)]   // длительность, программа
            let total = progs.reduce(0) { $0 + $1.0 }
            // Каждая программа меняет яркость ВСЕЙ гирлянды (участок мигает целиком минимум в 4–5 раз),
            // а каналы через один дают узор внутри. Кривая — на (канал × позиция на периметре × вариант искр).
            let lo = 0.08
            let lambda = 600.0, v = 160.0             // бегущий блок: длина волны 600 pt, 160 pt/с (было 240)
            let buckets = 8                            // позиция на периметре по модулю λ, 8 корзин по 75 pt
            for ch in 0..<4 {
                for b in 0..<buckets {
                    for variant in 0..<2 {
                        let pos = (Double(b) + 0.5) * lambda / Double(buckets)
                        var r = SplitMix(seed: UInt64(777 + ch * 31 + b * 131 + variant * 1009))
                        var sparks: [Double] = []
                        var t = r.next() * 0.8
                        while t < 20 { sparks.append(t); t += 0.7 + r.next() * 1.4 }
                        func progValue(_ prog: Int, _ t: Double) -> Double {
                            switch prog {
                            case 0: // попеременно 1+3 / 2+4 с темной паузой: 1,5 переключения в секунду
                                let c = t.truncatingRemainder(dividingBy: 1.333)
                                if c < 0.36 { return ch % 2 == 0 ? 1 : lo }
                                if c < 0.667 { return lo }
                                if c < 1.027 { return ch % 2 == 1 ? 1 : lo }
                                return lo
                            case 1: // бегущая волна: яркий блок бежит по кругу, внутри каналы 1→2→3→4
                                let ph = ((t * v - pos) / lambda).truncatingRemainder(dividingBy: 1)
                                let p = ph < 0 ? ph + 1 : ph
                                if p < 0.33 { return 1 }
                                let k = Int(t / 0.25) % 4
                                return ch == k ? 0.4 : lo
                            case 2: // плавное перетекание: четные и нечетные со сдвигом в четверть периода
                                let w = 0.5 + 0.5 * cos(2 * .pi * t / 2.5 + (ch % 2 == 0 ? 0 : .pi / 2))
                                return lo + (1 - lo) * w
                            case 3: // вспышки: все вместе до максимума и до 15%, период 1,6 с
                                let w = 0.5 + 0.5 * cos(2 * .pi * t / 1.6)
                                return 0.15 + 0.85 * w
                            case 4: // догонялки: по два канала, шаг 0,25 с, и общая темная пауза каждую секунду
                                if t.truncatingRemainder(dividingBy: 1.0) > 0.75 { return lo }
                                let k = Int(t / 0.25) % 4
                                return (ch == k || ch == (k + 1) % 4) ? 1 : lo
                            default: // искры: гирлянда тлеет на 20%, огни ярко вспыхивают; раз в 2 с — общий всплеск
                                if t.truncatingRemainder(dividingBy: 2.0) < 0.25 { return 1 }
                                for sp0 in sparks where t >= sp0 && t < sp0 + 0.16 { return 1 }
                                return 0.2
                            }
                        }
                        curves.append(bake(period: total * sp, attack: 0.035, decay: 0.08, rate: 24) { x0 in
                            let x = x0 / sp
                            var acc = 0.0
                            for (n, (dur, prog)) in progs.enumerated() {
                                if x < acc + dur {
                                    let t = x - acc
                                    let a = progValue(prog, t)
                                    // смена программы — плавное перетекание 0,45 с, без провала в темноту:
                                    // в переходе яркость не ниже 0,5
                                    let blend = 0.45
                                    if t > dur - blend {
                                        let k = (t - (dur - blend)) / blend
                                        let next = progs[(n + 1) % progs.count].1
                                        let b = progValue(next, t - dur + blend)
                                        let m = a * (1 - k) + b * k
                                        return max(m, 0.5 * sin(.pi * k))
                                    }
                                    return a
                                }
                                acc += dur
                            }
                            return 1
                        })
                    }
                }
            }
            pick = { u, _ in
                var sm = Double(u.s).truncatingRemainder(dividingBy: lambda)
                if sm < 0 { sm += lambda }                 // у углов позиция бывает отрицательной
                let b = max(0, min(buckets - 1, Int(sm / (lambda / Double(buckets)))))
                return ((u.ch * buckets + b) * 2 + Int(u.j * 2) % 2, 0)
            }
        }

        // Нагрузка: анимации Core Animation macOS перерисовывает на частоте экрана (120 Гц), заданную частоту
        // не слушает — замер: 8 и 15 Гц дают одинаковые +23% WindowServer. Поэтому яркость огней обновляет
        // свой таймер 15 раз в секунду (10 при экономии), а кривые запечены заранее.
        var tracks: [LightDriver.Track] = []
        let pw = mode == .festive || mode == .shuffle ? 1.0 : 0.8
        for u in units {
            var r = SplitMix(seed: UInt64(u.j * 1e12))
            let (ci, ph) = pick(u, &r)
            let c = curves[ci]
            var phase = ph.truncatingRemainder(dividingBy: 1)
            if phase < 0 { phase += 1 }
            u.ember.removeAllAnimations()
            tracks.append(LightDriver.Track(layer: u.ember, curve: ci, offset: c.period * (1 - phase), power: pw, g: u.g,
                                            igniteAt: ignite ? 0.4 + 2.0 * Double(u.s) / P : nil))
        }
        // отсвет на экране идет за ближними огнями тем же таймером; «Новогодняя» через 10 минут сама уходит на глубину 50%
        LightDriver.shared.set(key: key, curves: curves, tracks: tracks, glows: glows, fps: Double(fps),
                               softenAfter: (mode == .festive || mode == .shuffle) ? 600 : nil)
    }

    /// Выключение: огни гаснут волной по периметру за ~1,7 с.
    static func extinguish(units: [LightUnit], perimeter: CGFloat) {
        let now = CACurrentMediaTime()
        for u in units {
            let l = u.ember
            let cur = l.presentation()?.opacity ?? l.opacity
            let t0 = 1.5 * Double(u.s / max(perimeter, 1))
            l.removeAnimation(forKey: "blink")
            l.removeAnimation(forKey: "ignite")
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [cur, cur, 0].map { NSNumber(value: $0) }
            a.keyTimes = [0, NSNumber(value: t0 / 1.8), NSNumber(value: min(1, (t0 + 0.2) / 1.8))]
            a.duration = 1.8
            a.beginTime = l.convertTime(now, from: nil)
            a.fillMode = .forwards
            a.isRemovedOnCompletion = false
            l.opacity = 0
            l.add(a, forKey: "blink")
        }
    }

    /// Зажигание при запуске: огни разгораются волной от левого верхнего угла по часовой за ~2 с.
    private static func addIgnition(layer: CALayer, s: CGFloat, perimeter: Double, now: CFTimeInterval, power: Double, g: Float) {
        let t0 = 0.4 + 2.0 * Double(s) / perimeter
        let a = CAKeyframeAnimation(keyPath: "opacity")
        let total = 2.6
        a.values = [0, 0, Float(pow(1.0, power)) * g, Float(pow(0.85, power)) * g].map { NSNumber(value: $0) }
        a.keyTimes = [0, NSNumber(value: min(0.95, t0 / total)), NSNumber(value: min(0.97, (t0 + 0.25) / total)), 1]
        a.duration = total
        a.beginTime = layer.convertTime(now, from: nil)
        a.fillMode = .backwards
        a.isRemovedOnCompletion = true
        layer.add(a, forKey: "ignite")
    }

    /// Тень чуть «дышит»: широкая тень ±10% в противофазе к общему свету; отсвет — мягче диодов.
    static func applyAmbient(mode: BlinkMode, speed: Speed, shadows: [CALayer], glows: [CALayer], eco: Bool) {
        let now = CACurrentMediaTime()
        for (layers, amp) in [(shadows, 0.10), (glows, -0.25)] {
            for l in layers {
                l.removeAnimation(forKey: "ambient")
                guard mode == .breathe || mode == .wave || mode == .candle else { continue }
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = l.opacity
                a.toValue = l.opacity * Float(1 + amp)
                a.duration = 2.5 * speed.factor
                a.autoreverses = true
                a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.beginTime = l.convertTime(now, from: nil)
                if #available(macOS 12.0, *) { a.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: eco ? 8 : 12, preferred: eco ? 8 : 12) }
                l.add(a, forKey: "ambient")
            }
        }
    }
}


/// Обновляет яркость огней своим таймером (15 Гц): WindowServer перерисовывает гирлянду 15 раз в секунду, а не 120.
final class LightDriver {
    static let shared = LightDriver()
    struct Track {
        let layer: CALayer
        let curve: Int
        let offset: Double
        let power: Double
        let g: Float
        let igniteAt: Double?     // время от старта, когда огонь зажигается (волна при запуске)
    }
    private struct Group {
        var curves: [Blink.Curve]
        var tracks: [Track]
        var glows: [ScreenGarland.GlowBucket] = []
        var glowLast: [Float] = []
        var softenAfter: Double? = nil   // с этого времени (с) перепады яркости вдвое мельче
        var start: CFTimeInterval
        var fadeStart: CFTimeInterval?   // гашение волной
        var perimeterPos: [Double]       // 0…1 вдоль периметра — для волны гашения
        var last: [Float]
        var from: [Float]? = nil         // яркость в момент смены режима — плавный переход 0,4 с без провала
    }
    private var groups: [ObjectIdentifier: Group] = [:]
    private var timer: Timer?
    private var fps: Double = 15
    /// Пауза останавливает таймер целиком: спрятанная гирлянда не будит процессор.
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if paused { timer?.invalidate(); timer = nil } else { restart() }
        }
    }
    var isTicking: Bool { timer != nil }

    func set(key: AnyObject, curves: [Blink.Curve], tracks: [Track], glows: [ScreenGarland.GlowBucket] = [], fps: Double,
             softenAfter: Double? = nil) {
        let pos = tracks.map { t in min(1, max(0, ((t.igniteAt ?? 0.4) - 0.4) / 2.0)) }
        let prev = groups[ObjectIdentifier(key)]
        var fromVals: [Float]? = nil
        if prev != nil {
            fromVals = tracks.map { $0.layer.opacity }       // текущая яркость каждого огня
        }
        groups[ObjectIdentifier(key)] = Group(curves: curves, tracks: tracks, start: CACurrentMediaTime(), fadeStart: nil,
                                              perimeterPos: pos, last: Array(repeating: -1, count: tracks.count), from: fromVals)
        groups[ObjectIdentifier(key)]?.glows = glows
        groups[ObjectIdentifier(key)]?.glowLast = Array(repeating: -1, count: glows.count)
        groups[ObjectIdentifier(key)]?.softenAfter = softenAfter
        if self.fps != fps || timer == nil { self.fps = fps; if !paused { restart() } }
        tick()
    }

    func remove(key: AnyObject) { groups[ObjectIdentifier(key)] = nil }

    /// Огни гаснут волной по периметру за ~1,5 с (выключатель в окне).
    func fadeOut(key: AnyObject) { groups[ObjectIdentifier(key)]?.fadeStart = CACurrentMediaTime() }

    private func restart() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.2 / fps
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        guard !paused else { return }
        let now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (k, var g) in groups {
            let t = now - g.start
            var vals = [Float](repeating: 0, count: g.tracks.count)    // яркость огня в этот тик
            var envs = [Float](repeating: 1, count: g.tracks.count)    // зажигание и гашение волной (0…1)
            let soft: Float = g.softenAfter.map { Float(min(1, max(0, (t - $0) / 5))) } ?? 0
            for (i, tr) in g.tracks.enumerated() {
                let c = g.curves[tr.curve]
                let n = c.values.count
                var x = (t + tr.offset).truncatingRemainder(dividingBy: c.period) / c.period * Double(n - 1)
                if x < 0 { x += Double(n - 1) }
                let i0 = min(n - 1, Int(x)), i1 = min(n - 1, i0 + 1)
                let f = x - Double(i0)
                var L = Float(max(0, c.values[i0] * (1 - f) + c.values[i1] * f))
                if soft > 0 { L = L * (1 - soft) + (0.5 + 0.5 * L) * soft }
                var v = Float(pow(Double(L), tr.power)) * tr.g
                if let ig = tr.igniteAt {
                    let k = min(1, max(0, (t - ig) / 0.25))
                    v *= Float(k); envs[i] *= Float(k)
                }
                if let fs = g.fadeStart {
                    let k = min(1, max(0, (now - fs - 1.3 * g.perimeterPos[i]) / 0.2))
                    v *= Float(1 - k); envs[i] *= Float(1 - k)
                }
                if let fr = g.from, t < 0.4 {
                    let k = Float(t / 0.4); let e = k * k * (3 - 2 * k)
                    v = fr[i] * (1 - e) + v * e
                }
                vals[i] = v
                if abs(v - g.last[i]) > 0.004 {
                    tr.layer.opacity = v
                    g.last[i] = v
                }
            }
            // Отсвет: 0,5 × (огни зажжены) + 0,5 × средняя яркость ближних огней. Лампа гаснет — гаснет и ее свет
            // на экране, но не глубже 50%: отсвет собирает несколько огней и мягче диодов.
            for (j, b) in g.glows.enumerated() {
                var sv: Float = 0, se: Float = 0
                for m in b.members where m < vals.count { sv += vals[m]; se += envs[m] }
                let n = Float(max(1, b.members.count))
                let o = min(1, 0.5 * se / n + 0.5 * sv / n)
                if abs(o - g.glowLast[j]) > 0.004 {
                    b.layer.opacity = o
                    g.glowLast[j] = o
                }
            }
            groups[k] = g
        }
        CATransaction.commit()
    }
}
