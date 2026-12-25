import Foundation
import QuartzCore

/// Обновляет яркость огней своим таймером (15 Гц): WindowServer перерисовывает гирлянду 15 раз в секунду, а не 120.
///
/// Время у всех экранов общее: оно привязано к режиму, а не к окнам. Пересборка окон, новый монитор, смена питания
/// или пробуждение не сбивают фазу. Отсчет начинается заново при смене режима и при зажигании волной.
final class LightDriver {
    static let shared = LightDriver()
    struct Track {
        let layer: CALayer
        let curve: Int
        let phase: Double         // доля периода, на которую огонь отстает
        let g: Float
        let pos: Double           // 0…1 вдоль периметра: порядок в волне зажигания и гашения
    }
    private struct Group {
        var curves: [Blink.Curve]
        var tracks: [Track]
        var glows: [ScreenGarland.GlowBucket]
        var glowLast: [Float]
        var softenAfter: Double?         // с этого времени (с) перепады яркости вдвое мельче
        var epoch: CFTimeInterval        // начало режима, общее для экранов
        var softStart: CFTimeInterval
        var changed: CFTimeInterval      // когда применили режим: от этого момента идет плавный переход
        var igniteStart: CFTimeInterval?
        var fadeStart: CFTimeInterval?   // гашение волной
        var last: [Float]
        var from: [Float]?               // яркость в момент смены режима — плавный переход 0,4 с без провала
        var still: Bool                  // кривые постоянные: после переходов обновлять нечего
        var hidden = false
    }
    private struct Clock { var scene: String; var pace: Double; var epoch: CFTimeInterval; var softStart: CFTimeInterval }

    static let blend = 0.4, igniteTotal = 2.65, fadeTotal = 1.5

    private var groups: [ObjectIdentifier: Group] = [:]
    private var clock: Clock?
    private var timer: Timer?
    private var fps: Double = 15
    /// Часы можно подменить в проверках: кадры считаются без ожидания.
    var now: () -> CFTimeInterval = CACurrentMediaTime
    /// Пауза останавливает таймер целиком: спрятанная гирлянда не будит процессор.
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if paused { stop() } else { restart() }
        }
    }
    var isTicking: Bool { timer != nil }

    func set(key: AnyObject, curves: [Blink.Curve], tracks: [Track], glows: [ScreenGarland.GlowBucket] = [], fps: Double,
             softenAfter: Double? = nil, scene: String = "", pace: Double = 1, ignite: Bool = false) {
        let id = ObjectIdentifier(key), t = now()
        let c = advance(scene: scene, pace: pace, ignite: ignite, now: t)
        let prev = groups[id]
        // Тот же режим на тех же огнях продолжается сам; переход нужен, если кривые другие или огонь еще не разгорелся
        var from: [Float]?
        if let p = prev {
            let settled = p.fadeStart == nil && p.from == nil && p.igniteStart == nil
            if ignite || !settled || p.epoch != c.epoch { from = tracks.map { $0.layer.opacity } }
        }
        let still = !curves.isEmpty && curves.allSatisfy { c in c.values.allSatisfy { $0 == c.values[0] } }
        groups[id] = Group(curves: curves, tracks: tracks, glows: glows, glowLast: Array(repeating: -1, count: glows.count),
                           softenAfter: softenAfter, epoch: c.epoch, softStart: c.softStart, changed: t,
                           igniteStart: ignite ? t : nil, fadeStart: nil,
                           last: Array(repeating: -1, count: tracks.count), from: from, still: still, hidden: prev?.hidden ?? false)
        if self.fps != fps || timer == nil { self.fps = fps; restart() }
        update([id])
    }

    /// Общие часы режима. Другая скорость сохраняет место в цикле: комета не прыгает.
    private func advance(scene: String, pace: Double, ignite: Bool, now t: CFTimeInterval) -> Clock {
        var c = clock ?? Clock(scene: scene, pace: pace, epoch: t, softStart: t)
        // экраны применяются по очереди за миллисекунды: все получают одно начало
        if c.scene != scene || (ignite && t - c.epoch > 0.5) {
            c = Clock(scene: scene, pace: pace, epoch: t, softStart: t)
        } else if c.pace != pace {
            c.epoch = t - (t - c.epoch) * pace / c.pace
            c.pace = pace
        }
        clock = c
        return c
    }

    func remove(key: AnyObject) {
        groups[ObjectIdentifier(key)] = nil
        if groups.isEmpty { stop() }
    }

    /// Огни гаснут волной по периметру за ~1,5 с (выключатель в окне).
    func fadeOut(key: AnyObject) {
        groups[ObjectIdentifier(key)]?.fadeStart = now()
        if timer == nil { restart() }
    }

    /// Гирлянду на этом экране показывают. Снимает гашение: погашенная выключателем и показанная клавишами горит, а не остается темной.
    func show(key: AnyObject) {
        let id = ObjectIdentifier(key)
        guard var g = groups[id], g.hidden || g.fadeStart != nil else { return }
        if g.fadeStart != nil {
            g.fadeStart = nil; g.from = g.tracks.map { $0.layer.opacity }; g.changed = now()
        }
        g.hidden = false
        groups[id] = g
        if timer == nil { restart() }
        update([id])
    }

    /// Гирлянда на этом экране спрятана: ее огни не считаются, остальные экраны идут дальше.
    func hide(key: AnyObject) { groups[ObjectIdentifier(key)]?.hidden = true }

    private func stop() { timer?.invalidate(); timer = nil }

    private func restart() {
        stop()
        guard !paused, !groups.isEmpty else { return }
        let t = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.2 / fps
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        update(Array(groups.keys))
        // «Уменьшить движение»: огни неподвижны, таймер не нужен
        if timer != nil, !groups.isEmpty, groups.values.allSatisfy({ $0.still && $0.from == nil && $0.igniteStart == nil && $0.fadeStart == nil }) { stop() }
    }

    private static func smooth(_ x: Double) -> Float { let k = Float(min(1, max(0, x))); return k * k * (3 - 2 * k) }

    private func update(_ ids: [ObjectIdentifier]) {
        guard !paused else { return }
        let now = self.now()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in ids {
            guard var g = groups[id], !g.hidden else { continue }
            groups[id] = nil                                           // единственная ссылка: массивы не копируются каждый кадр
            let t = now - g.epoch
            var vals = [Float](repeating: 0, count: g.tracks.count)    // яркость огня в этот тик
            var envs = [Float](repeating: 1, count: g.tracks.count)    // зажигание и гашение волной (0…1)
            let soft: Float = g.softenAfter.map { Float(min(1, max(0, (now - g.softStart - $0) / 5))) } ?? 0
            if let s = g.igniteStart, now - s > Self.igniteTotal { g.igniteStart = nil }
            if g.from != nil, now - g.changed >= Self.blend { g.from = nil }
            let mix = g.from == nil ? 1 : Self.smooth((now - g.changed) / Self.blend)
            for (i, tr) in g.tracks.enumerated() {
                let c = g.curves[tr.curve]
                var v = c.value(t / c.period - tr.phase)
                if soft > 0 { v = v * (1 - soft) + (0.5 + 0.5 * v) * soft }
                v *= tr.g
                if let s = g.igniteStart {
                    let k = Self.smooth((now - s - 0.4 - 2.0 * tr.pos) / 0.25)
                    v *= k; envs[i] *= k
                }
                if let fs = g.fadeStart {
                    let k = 1 - Self.smooth((now - fs - 1.3 * tr.pos) / 0.2)
                    v *= k; envs[i] *= k
                }
                if let fr = g.from { v = fr[i] * (1 - mix) + v * mix }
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
            groups[id] = g
        }
        CATransaction.commit()
    }
}
