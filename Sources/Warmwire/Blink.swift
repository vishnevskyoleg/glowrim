import Foundation
import QuartzCore

/// Мигание огней.
/// - Яркость L(t) запекается заранее с инерцией накала (`Curve`), `LightDriver` читает ее своим таймером 15 раз в секунду.
/// - Ядро лежит внутри тела огня и гаснет вместе с ним; яркость тела L^0,8, у «Новогодней» L.
/// - Кривые одного режима одинаковы для всех экранов: период от экрана не зависит, целое число волн на периметр
///   подбирается длиной волны. Поэтому соседние экраны идут в такт, а в точке, где периметр замыкается, нет шва.
/// - Безопасность вспышек (WCAG 2.3.1): не больше 3 вспышек в любую секунду на огонь и на всю рамку при любой скорости.
///   Проверка: tools/selfcheck/light.sh.
enum Blink {
    struct Curve {
        let values: [Float]       // последняя точка равна первой
        let period: Double

        /// Яркость в момент, заданный в периодах кривой: целая часть не важна, работает и для отрицательных.
        func value(_ cycles: Double) -> Float {
            let x = (cycles - cycles.rounded(.down)) * Double(values.count - 1)
            let i = min(values.count - 1, Int(x)), f = Float(x - Double(i))
            return values[i] * (1 - f) + values[min(values.count - 1, i + 1)] * f
        }
    }

    /// Набор кривых режима и правило, какая кривая и какая фаза достается огню.
    struct Program {
        let curves: [Curve]
        let pick: (LightUnit, Double) -> (Int, Double)     // огонь, периметр → индекс кривой и фаза 0…1
    }

    static func bake(period: Double, power: Double = 0.8, attack: Double = 0.06, decay: Double = 0.16, rate: Double = 24,
                     target: (Double) -> Double) -> Curve {
        // точки стоят ровно по периоду: последняя совпадает с первой, цикл не растягивается и не дергается
        let every = max(1, Int(240 / rate)), points = max(2, Int((period * 240 / Double(every)).rounded()))
        let n = points * every, dt = period / Double(n)
        let up = 1 - exp(-dt / attack), down = 1 - exp(-dt / decay)
        var L = target(0)
        var out: [Float] = []
        out.reserveCapacity(points + 1)
        for pass in 0..<2 {                       // второй проход — цикл замыкается без скачка
            for i in 0..<n {
                let T = target(Double(i) * dt)
                L += (T - L) * (T > L ? up : down)
                if pass == 1, i % every == 0 { out.append(Float(power == 1 ? L : pow(max(0, L), power))) }
            }
        }
        out.append(out[0])
        return Curve(values: out, period: period)
    }

    /// Набор кривых последнего режима: у всех экранов он общий, второй и третий экран ничего не пересчитывают.
    private static var cache: (mode: BlinkMode, speed: Speed, program: Program)?

    static func program(_ mode: BlinkMode, _ speed: Speed) -> Program {
        if let c = cache, c.mode == mode, c.speed == speed { return c.program }
        let p = make(mode, speed)
        cache = (mode, speed, p)
        return p
    }

    /// Доля пути по периметру 0…1; у левого верхнего угла положение бывает отрицательным.
    static func along(_ s: CGFloat, _ P: Double) -> Double { wrap(Double(s) / P, 1) }

    /// Остаток от деления 0…m и для отрицательных чисел.
    static func wrap(_ x: Double, _ m: Double) -> Double { x - m * (x / m).rounded(.down) }

    /// Случайная добавка огня: зависит только от самого огня, поэтому после пересборки остается прежней.
    private static func dice(_ u: LightUnit) -> SplitMix { SplitMix(seed: UInt64(u.j * 1e12)) }

    private static func make(_ mode: BlinkMode, _ speed: Speed) -> Program {
        let sp = speed.factor
        var curves: [Curve] = []
        let pick: (LightUnit, Double) -> (Int, Double)
        switch mode {
        case .steady:
            // лампа слегка «живет»: 0,94–1,0, свой период 5–9 с
            for i in 0..<6 {
                let per = 5.0 + Double(i) * 0.8
                curves.append(bake(period: per, rate: 8) { t in 1 - 0.06 * (0.5 - 0.5 * cos(2 * .pi * t / per)) })
            }
            pick = { u, _ in var r = dice(u); return (Int(u.j * 6) % 6, r.next()) }
        case .breathe:
            let per = 4.0 * sp, lo = 0.42
            curves.append(bake(period: per, rate: 12) { t in
                let x = t / per
                let inh = 1.6 / 4, top = 1.85 / 4, exh = 3.75 / 4
                func ease(_ v: Double) -> Double { v * v * (3 - 2 * v) }
                if x < inh { return lo + (1 - lo) * ease(x / inh) }
                if x < top { return 1 }
                if x < exh { return 1 - (1 - lo) * ease((x - top) / (exh - top)) }
                return lo
            })
            // запаздывание до 0,15 периода к дальнему углу и обратно: на замыкании периметра фаза та же
            pick = { u, P in
                var r = dice(u)
                return (0, 0.075 * (1 - cos(2 * .pi * along(u.s, P))) + (r.next() - 0.5) * 0.08)
            }
        case .chase:
            // кометы: по одной примерно на 1500 pt, голова с хвостом занимает 350/1500 волны. Период один для всех
            // экранов, поэтому кометы выходят из угла одновременно; скорость около 160 pt/с.
            // База 0,42: гирлянда не гаснет.
            let per = 1500.0 / 160 * sp
            let headFrac = 350.0 / 1500
            curves.append(bake(period: per, attack: 0.05, decay: 0.18) { t in
                let x = (t / per) / headFrac            // 0…1 — проходит комета: яркая голова, затухающий хвост
                return x < 1 ? 1.0 - 0.5 * x : 0.42
            })
            pick = { u, P in
                var r = dice(u)
                return (0, along(u.s, P) * max(2, (P / 1500).rounded()) + (r.next() - 0.5) * 0.06)
            }
        case .wave:
            let per = 4.0 * sp
            curves.append(bake(period: per, rate: 16) { t in
                let S = 0.5 - 0.5 * cos(2 * .pi * t / per)
                return 0.42 + 0.58 * pow(S, 1.5)
            })
            pick = { u, P in (0, along(u.s, P) * max(2, (P / 950).rounded())) }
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
            // ровный свет 0,55 и короткие искры: каждый огонь вспыхивает раз в 14 с
            for i in 0..<16 {
                let len = 14.0 * sp
                var r = SplitMix(seed: UInt64(5000 + i * 104729))
                let at = r.next() * (len - 2)
                curves.append(bake(period: len, attack: 0.03, decay: 0.12, rate: 20) { x in
                    if x >= at && x < at + 0.30 { return 1.0 }
                    return 0.55 + 0.03 * sin(4 * .pi * x / len)
                })
            }
            pick = { u, _ in var r = dice(u); return (Int(r.next() * 16) % 16, r.next()) }
        case .candle:
            for i in 0..<24 {
                let len = 23.0 * sp
                var r = SplitMix(seed: UInt64(9000 + i * 31337))
                let p1 = r.next() * 6.28, p2 = r.next() * 6.28, p3 = r.next() * 6.28
                let draft = r.next() * (len / 3)
                curves.append(bake(period: len, attack: 0.08, decay: 0.25, rate: 16) { x in
                    var v = 0.70 + 0.22 * sin(2 * .pi * x / (2.3 * sp) + p1) + 0.08 * sin(2 * .pi * 28 * x / len + p2)
                        + 0.03 * sin(2 * .pi * 56 * x / len + p3)     // 28 и 56 волн на цикл: стык без скачка
                    // «сквозняк»: пламя приседает на 0,6 с
                    for k in 0..<3 { let d = draft + Double(k) * len / 3; if x >= d.truncatingRemainder(dividingBy: len) && x < d.truncatingRemainder(dividingBy: len) + 0.6 { v = 0.40 } }
                    return min(1, v)
                })
            }
            pick = { u, _ in (abs(u.family &* 2654435761) % 24, 0) }
        case .festive, .shuffle:
            // «Новогодняя»: как настоящая гирлянда с контроллером — 4 канала через один вдоль провода,
            // шесть программ сменяют друг друга сами (12–20 с каждая). Погасший канал 10%, горящий 100%,
            // фронты ~100 мс, не чаще 3 вспышек в секунду на огонь. Вся гирлянда синхронна.
            let progs: [(Double, Int)] = [(16, 0), (14, 1), (18, 2), (13, 3), (17, 4), (15, 5)]   // длительность, программа
            let total = progs.reduce(0) { $0 + $1.0 }
            // Каждая программа меняет яркость ВСЕЙ гирлянды (участок мигает целиком минимум в 4–5 раз),
            // а каналы через один дают узор внутри. Кривая — на (канал × позиция на периметре).
            let lo = 0.08
            // бегущий блок: волна около 600 pt (целое число волн на периметр), проходит за 3,75 с, то есть около 160 pt/с;
            // 16 позиций по длине волны, чтобы блок ехал, а не перескакивал
            let buckets = 16, wavePeriod = 3.75
            for ch in 0..<4 {
                for b in 0..<buckets {
                    let pos = (Double(b) + 0.5) / Double(buckets)
                    var r = SplitMix(seed: UInt64(777 + ch * 31 + b * 131))
                    var sparks: [Double] = []
                    // между общими всплесками (раз в 2 с) одна искра, не ближе 0,5 с к соседнему всплеску:
                    // иначе на «Быстро» выходит 4 вспышки в секунду
                    for i in 0..<10 { sparks.append(2 * Double(i) + 0.5 + r.next()) }
                    func progValue(_ prog: Int, _ t: Double) -> Double {
                        switch prog {
                        case 0: // попеременно 1+3 / 2+4 с темной паузой: 1,5 переключения в секунду
                            let c = wrap(t, 1.333)
                            if c < 0.36 { return ch % 2 == 0 ? 1 : lo }
                            if c < 0.667 { return lo }
                            if c < 1.027 { return ch % 2 == 1 ? 1 : lo }
                            return lo
                        case 1: // бегущая волна: яркий блок бежит по кругу, внутри каналы 1→2→3→4
                            let p = wrap(t / wavePeriod - pos, 1)
                            if p < 0.33 { return 1 }
                            let k = Int(wrap(t, 1) / 0.25)
                            return ch == k ? 0.4 : lo
                        case 2: // плавное перетекание: четные и нечетные со сдвигом в четверть периода
                            let w = 0.5 + 0.5 * cos(2 * .pi * t / 2.5 + (ch % 2 == 0 ? 0 : .pi / 2))
                            return lo + (1 - lo) * w
                        case 3: // вспышки: все вместе до максимума и до 15%, период 1,6 с
                            let w = 0.5 + 0.5 * cos(2 * .pi * t / 1.6)
                            return 0.15 + 0.85 * w
                        case 4: // догонялки: по два канала, шаг 0,25 с, и общая темная пауза каждую секунду
                            if wrap(t, 1) > 0.75 { return lo }
                            let k = Int(wrap(t, 1) / 0.25)
                            return (ch == k || ch == (k + 1) % 4) ? 1 : lo
                        default: // искры: гирлянда тлеет на 20%, огни ярко вспыхивают; раз в 2 с — общий всплеск
                            if wrap(t, 2) < 0.25 { return 1 }
                            for sp0 in sparks where t >= sp0 && t < sp0 + 0.16 { return 1 }
                            return 0.2
                        }
                    }
                    curves.append(bake(period: total * sp, power: 1, attack: 0.035, decay: 0.08, rate: 24) { x0 in
                        let x = x0 / sp
                        var acc = 0.0
                        for (n, (dur, prog)) in progs.enumerated() {
                            if x < acc + dur {
                                let t = x - acc
                                let a = progValue(prog, t)
                                // смена программы — плавное перетекание 0,45 с, без провала в темноту: в переходе яркость
                                // не ниже 0,5. Следующая программа входит с отрицательного времени и дальше идет без скачка.
                                let blend = 0.45
                                if t > dur - blend {
                                    let k = (t - (dur - blend)) / blend
                                    let next = progs[(n + 1) % progs.count].1
                                    let b = progValue(next, t - dur)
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
            pick = { u, P in
                let x = wrap(along(u.s, P) * max(1, (P / 600).rounded()), 1)
                return (u.ch * buckets + min(buckets - 1, Int(x * Double(buckets))), 0)
            }
        }
        return Program(curves: curves, pick: pick)
    }

    /// «Уменьшить движение»: огни горят неподвижно.
    private static let still = Program(curves: [Curve(values: [0.976, 0.976], period: 1)], pick: { _, _ in (0, 0) })

    static func apply(key: AnyObject, mode: BlinkMode, speed: Speed, units: [LightUnit], glows: [ScreenGarland.GlowBucket], perimeter: CGFloat, eco: Bool,
                      reduceMotion: Bool, ignite: Bool) {
        if UserDefaults.standard.bool(forKey: "testNoAnim") { LightDriver.shared.remove(key: key); return }
        let fpsOverride = UserDefaults.standard.integer(forKey: "testFps")
        // Нагрузка: анимации Core Animation macOS перерисовывает на частоте экрана (120 Гц), заданную частоту
        // не слушает: замер 8 и 15 Гц дал одинаковые +23% WindowServer. Поэтому яркость огней обновляет
        // свой таймер 15 раз в секунду (10 при экономии), а кривые запечены заранее.
        let fps = fpsOverride > 0 ? Double(fpsOverride) : (eco ? 10 : 15)
        let P = Double(max(perimeter, 1))
        let prog = reduceMotion ? still : program(mode, speed)
        let tracks = units.map { u -> LightDriver.Track in
            let (ci, ph) = prog.pick(u, P)
            return LightDriver.Track(layer: u.ember, curve: ci, phase: ph, g: u.g, pos: reduceMotion ? 0 : along(u.s, P))
        }
        // отсвет на экране идет за ближними огнями тем же таймером; «Новогодняя» через 10 минут сама уходит на глубину 50%
        let festive = !reduceMotion && (mode == .festive || mode == .shuffle)
        LightDriver.shared.set(key: key, curves: prog.curves, tracks: tracks, glows: glows, fps: fps,
                               softenAfter: festive ? 600 : nil, scene: reduceMotion ? "still" : "\(mode.rawValue)",
                               pace: speed.factor, ignite: ignite)
    }
}
