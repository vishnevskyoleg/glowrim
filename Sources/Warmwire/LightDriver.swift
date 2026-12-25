import Foundation
import QuartzCore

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
