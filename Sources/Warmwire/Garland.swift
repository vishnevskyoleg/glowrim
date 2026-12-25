import AppKit
import QuartzCore

/// Один диод (или пучок «меха света»): два слоя — белое ядро и теплое тело с ореолом.
struct LightUnit {
    let core: CALayer
    let ember: CALayer
    let s: CGFloat          // позиция вдоль периметра по часовой стрелке, pt
    let family: Int         // «семья» из 4–6 соседних диодов
    let j: Double           // случайное 0…1
    let g: Float            // постоянный разброс яркости 0,88…1
    var ch: Int = 0         // канал 0…3 «через один» вдоль провода (как в настоящей гирлянде с контроллером)
}

// MARK: - Гирлянда одного экрана

final class ScreenGarland {
    let display: DisplayInfo
    let layout: GarlandLayout
    private(set) var panels: [GarlandPanel] = []
    private(set) var units: [LightUnit] = []
    private(set) var wideShadowLayers: [CALayer] = []
    private(set) var lightHolders: [CALayer] = []
    private var curBases: [CALayer] = []        // базы текущей панели (запекаются)
    private var curLights: [CALayer] = []       // свет текущей панели (не запекается)
    private var wireIndex = 0                   // сквозной номер огня вдоль провода → канал «через один»
    private var topPanels: [(GarlandPanel, NSRect)] = []
    private var topUp = false

    /// Верхняя гирлянда наполовину уезжает под строку меню (окно развернуто до верха) и возвращается.
    func slideTop(up: Bool) {
        guard up != topUp else { return }
        topUp = up
        for (p, frame) in topPanels {
            var r = frame
            // под строкой меню остаются только кончики иголок (~15 pt), вкладки браузера свободны
            if up { r.origin.y += max(0, (F * 0.92 - 15).rounded()) }
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.35
                p.animator().setFrame(r, display: false)
            }
        }
    }
    private(set) var hoverMasks: [GarlandPanel: HoverMask] = [:]
    /// Отсвет на экран: корзины по ~260 pt вдоль края, каждая мигает вместе с ближними огнями.
    struct GlowBucket { let layer: CALayer; let members: [Int] }
    private(set) var glowBuckets: [GlowBucket] = []
    /// Контейнеры отсвета на панель: им ставится яркость из настроек, как и огням.
    private(set) var glowHolders: [CALayer] = []
    /// Области наведения указателя (экранные координаты) для полупрозрачности.
    private(set) var hoverRects: [(GarlandPanel, NSRect)] = []
    var suppressed = true

    private var pieces: ModelPieces!     // нужна только на время сборки, потом отпускаем (память)
    private let light: Bool
    private var rng: SplitMix
    private let model: String
    private let seed: Int
    private let colorTag: String
    private var baked: [BakedPanel] = []      // держит общие картинки, пока жива гирлянда
    private var baking = true                 // false: картинки этого окна уже готовы, слои для запекания не нужны

    /// seed различает мерцание экранов. Ветки уложены одинаково, поэтому одинаковые экраны делят картинки.
    init(display: DisplayInfo, dock: DockInfo, pieces: ModelPieces, settings: Settings, lightBackdrop: Bool, hostsSign: Bool, seed: Int) {
        self.display = display
        self.pieces = pieces
        self.light = lightBackdrop
        layout = GarlandLayout.make(display: display, dock: dock, metrics: pieces.metrics, edges: settings.effectiveEdges, thickness: settings.thickness)
        rng = SplitMix(seed: 7919 + 17)
        model = pieces.all.first?.info.name ?? ""
        self.seed = seed
        colorTag = BakeCache.tag(display.colorSpace)
        pieces.loadLights(lightBackdrop: lightBackdrop)
        build(settings: settings, hostsSign: hostsSign)
        self.pieces = nil
    }

    // MARK: окна и слои по готовой раскладке

    private var F: CGFloat { layout.thickness }
    private var k: CGFloat { layout.k }
    var perimeter: CGFloat { layout.perimeter }

    /// Полоса вдоль края: ветки, тени, отсвет, огни.
    private func buildStrip(_ st: GarlandLayout.Strip) {
        let frame = st.frame, center = st.center, angle = st.angle, length = st.length, ov = st.overhang, sOffset = st.sOffset
        let scale = display.scale, margin = GarlandLayout.margin
        let p = GarlandPanel(frame: frame, level: GarlandPanel.garlandLevel)
        p.alphaValue = 0
        let root = p.contentView!.layer!
        root.contentsScale = scale
        let Dc = F + margin + ov
        // контейнер полосы: x вдоль края, y от внешней линии внутрь (перевернутая геометрия = как в картинке)
        func container() -> CALayer {
            let c = CALayer()
            c.isGeometryFlipped = true
            c.bounds = CGRect(x: 0, y: 0, width: length, height: Dc)
            c.position = center
            c.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            root.addSublayer(c)
            return c
        }
        let glowC = container(), wideC = container(), contactC = container(), bodyC = container()
        // тень: смещение вниз и чуть вправо на экране → в координаты полосы
        func toStrip(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            // экран: y вверх; полоса: y вниз (flipped) и повернута на angle
            let c = cos(-angle), s = sin(-angle)
            let x = dx * c - dy * s, y = dx * s + dy * c
            return CGPoint(x: x, y: -y)
        }
        let contactOff = toStrip(1.0, -2.5), wideOff = toStrip(2.5, -7.0)
        curBases = []; curLights = []
        let u0 = units.count
        let key = bakeKey("\(st.side.rawValue)|\(st.segments)|\(st.shadowFrom)|\(st.shadowTo)|\(center)|\(ov)|\(layout.overlap)", size: frame.size)
        let ready = begin(key)
        for seg in st.segments {
            layoutSegment(from: seg.from, to: seg.to, endAtStart: seg.endAtStart, endAtEnd: seg.endAtEnd, ov: ov, overlapPt: layout.overlap,
                          body: bodyC, glow: glowC, wide: wideC, contact: contactC,
                          contactOff: contactOff, wideOff: wideOff, sOffset: sOffset, scale: scale, shadowRange: (st.shadowFrom, st.shadowTo))
        }
        contactC.opacity = light ? 0.45 : 0.40
        wideC.opacity = light ? 0.20 : 0.24
        glowC.opacity = light ? 0.4 : 1.0
        // Отсвет — отдельной картинкой, нарезанной на корзины вдоль края: корзина мигает с ближними огнями.
        // Тени и хвоя по-прежнему одна картинка на панель; анимируются огни и 4–8 корзин отсвета.
        let images = finish(ready, key: key, root: root, size: frame.size, scale: scale, glow: glowC, shadows: [wideC, contactC])
        if let glowImg = images.glow {
            let alongX = angle == 0 || angle == .pi
            func axis(_ s: CGFloat) -> CGFloat {      // позиция огня вдоль панели (x или y панели)
                let px = s - sOffset
                return (angle == .pi || angle == -.pi / 2) ? length - px : px
            }
            addGlowBuckets(root: root, image: glowImg, size: frame.size, alongX: alongX,
                           members: (u0..<units.count).map { ($0, axis(units[$0].s)) })
        }
        panels.append(p)
        hoverRects.append((p, frame))
        hoverMasks[p] = HoverMask(root: root, alongX: angle == 0 || angle == .pi)
        if angle == 0 { topPanels.append((p, frame)) }
    }

    private func build(settings: Settings, hostsSign: Bool) {
        let f = display.frame, W = f.width, topY = layout.topY
        let scale = display.scale, margin = GarlandLayout.margin
        let hasTop = settings.effectiveEdges.top
        let level = GarlandPanel.garlandLevel
        layout.strips.forEach(buildStrip)

        // --- надпись под вырезом камеры (один экран, когда есть верхняя гирлянда)
        if hasTop, hostsSign, let name = settings.sign.assetName, let art = SignArt(name: name) {
            let k = (W * 0.26) / art.signWidth                    // pt на px картинки: ширина надписи ≈ 26% экрана
            let w = art.width * k, h = art.height * k
            // верх надписи (без полей) — у нижнего края плотного тела верхней гирлянды
            let topOfSign = topY - F * 0.78
            let frame = NSRect(x: f.minX + (W - w) / 2, y: f.minY + topOfSign - h + art.pad * k, width: w, height: h)
            let p = GarlandPanel(frame: frame, level: level)
            p.alphaValue = 0
            let root = p.contentView!.layer!
            root.contentsScale = scale
            let base = CALayer()
            base.frame = root.bounds
            base.contents = art.base
            base.contentsGravity = .resize
            base.contentsScale = scale
            root.addSublayer(base)
            let lights = CALayer()
            lights.frame = root.bounds
            lights.allowsGroupOpacity = false
            root.addSublayer(lights)
            // свет режется на вертикальные полосы — «каналы»: в «Новогодней» огонь бежит по буквам и вспыхивает целиком
            let n = 16
            let pxW = CGFloat(art.light.width) / CGFloat(n)
            for i in 0..<n {
                guard let crop = art.light.cropping(to: CGRect(x: CGFloat(i) * pxW, y: 0, width: pxW, height: CGFloat(art.light.height))) else { continue }
                let l = CALayer()
                l.frame = CGRect(x: CGFloat(i) * w / CGFloat(n), y: 0, width: w / CGFloat(n), height: h)
                l.contents = crop
                l.contentsGravity = .resize
                l.contentsScale = scale
                lights.addSublayer(l)
                let sx = frame.midX - f.minX - w / 2 + (CGFloat(i) + 0.5) * w / CGFloat(n)
                units.append(LightUnit(core: CALayer(), ember: l, s: sx, family: 900_000 + i / 2, j: rng.next(),
                                       g: 1, ch: i % 4))
            }
            lightHolders.append(lights)
            panels.append(p)
            hoverRects.append((p, frame))
            hoverMasks[p] = HoverMask(root: root, alongX: true)
        }

        // --- огни по контуру выреза камеры (опция): U-образная нить вдоль кромки выреза, над строкой меню
        if settings.notchLights, hostsSign, let l = display.notchLeft, let r = display.notchRight,
           r.minX - l.maxX > 40 {
            let nh = display.safeTop
            let nx0 = l.maxX, nx1 = r.minX
            let pad: CGFloat = 26
            let frame = NSRect(x: f.minX + nx0 - pad, y: f.maxY - nh - pad, width: nx1 - nx0 + 2 * pad, height: nh + pad)
            let p = GarlandPanel(frame: frame, level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1))
            p.alphaValue = 0
            let root = p.contentView!.layer!
            root.contentsScale = scale
            let lights = CALayer(); lights.frame = root.bounds; lights.allowsGroupOpacity = false
            root.addSublayer(lights)
            // путь в координатах панели (y вверх): вниз по левой кромке, по низу, вверх по правой; 5 pt от кромки
            let off: CGFloat = 5, rad: CGFloat = 10
            let xl = pad - off, xr = frame.width - pad + off, yb = pad - off, yt = frame.height
            let len = (yt - yb) * 2 + (xr - xl)
            let step: CGFloat = 13
            let n = max(6, Int(len / step))
            let (coreImg, emberImg) = NotchArt.images(scale: scale)
            for i in 0..<n {
                let d = (CGFloat(i) + 0.5) * len / CGFloat(n)
                var pt: CGPoint
                if d < yt - yb { pt = CGPoint(x: xl, y: yt - d) }
                else if d < yt - yb + (xr - xl) { pt = CGPoint(x: xl + (d - (yt - yb)), y: yb) }
                else { pt = CGPoint(x: xr, y: yb + (d - (yt - yb) - (xr - xl))) }
                // скругление нижних углов выреза
                if pt.y < yb + rad && (pt.x < xl + rad || pt.x > xr - rad) { pt.y = max(pt.y, yb + 2) }
                let e = CALayer(); e.frame = CGRect(x: pt.x - rad, y: pt.y - rad, width: rad * 2, height: rad * 2)
                e.contents = emberImg; e.contentsScale = scale; e.allowsGroupOpacity = false
                let c = CALayer(); c.frame = CGRect(x: rad - 2.2, y: rad - 2.2, width: 4.4, height: 4.4)
                c.contents = coreImg; c.contentsScale = scale
                e.addSublayer(c); lights.addSublayer(e)
                let sx = frame.minX - f.minX + pt.x
                units.append(LightUnit(core: c, ember: e, s: sx, family: 800_000 + i / 3, j: rng.next(), g: 1, ch: i % 4))
            }
            lightHolders.append(lights)
            panels.append(p)
        }

        // --- углы (поверх полос)
        if let corner = pieces.corner {
            let S = layout.cornerSize, pc = S + margin
            for item in layout.corners {
                let frame = item.frame, anchorPt = item.anchor, angle = item.angle, sBase = item.sBase
                let p = GarlandPanel(frame: frame, level: level)
                p.alphaValue = 0
                let root = p.contentView!.layer!
                root.contentsScale = scale
                func container() -> CALayer {
                    let c = CALayer()
                    c.isGeometryFlipped = true
                    c.anchorPoint = CGPoint(x: 0, y: 1)          // левый верхний угол детали
                    c.bounds = CGRect(x: 0, y: 0, width: S + 200, height: S + 200)
                    c.position = anchorPt
                    c.setAffineTransform(CGAffineTransform(rotationAngle: angle))
                    root.addSublayer(c)
                    return c
                }
                let glowC = container(), wideC = container(), contactC = container(), bodyC = container()
                let c = cos(-angle), s = sin(-angle)
                func toLocal(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: dx * c - dy * s, y: -(dx * s + dy * c)) }
                let rect = CGRect(x: 0, y: 0, width: S, height: S)
                curBases = []; curLights = []
                let u0 = units.count
                let key = bakeKey("угол \(item.corner.rawValue)|\(anchorPt)|\(S)", size: frame.size)
                let ready = begin(key)
                placePiece(corner, rect: rect, flipX: false, body: bodyC, glow: glowC, wide: wideC, contact: contactC,
                           contactOff: toLocal(1.0, -2.5), wideOff: toLocal(2.5, -7.0), scale: scale,
                           sFor: { x, y in sBase + (x > y ? x : -y) })
                contactC.opacity = light ? 0.45 : 0.40
                wideC.opacity = light ? 0.20 : 0.24
                glowC.opacity = light ? 0.4 : 1.0
                let images = finish(ready, key: key, root: root, size: frame.size, scale: scale, glow: glowC, shadows: [wideC, contactC], corner: true)
                if let glowImg = images.glow {      // угол — одна корзина на все его огни
                    addGlowBuckets(root: root, image: glowImg, size: frame.size, alongX: true,
                                   members: (u0..<units.count).map { ($0, frame.width / 2) }, single: true)
                }
                panels.append(p)
                hoverMasks[p] = HoverMask(root: root, alongX: true)
                if angle == 0 || angle == -.pi / 2 { topPanels.append((p, frame)) }
                // угол: только полоса шириной F вдоль двух краев
                let fr = frame
                let ax = anchorPt.x < pc / 2, ay = anchorPt.y > pc / 2
                hoverRects.append((p, NSRect(x: ax ? fr.minX : fr.maxX - F, y: fr.minY, width: F, height: fr.height)))
                hoverRects.append((p, NSRect(x: fr.minX, y: ay ? fr.maxY - F : fr.minY, width: fr.width, height: F)))
            }
        }
    }

    /// Укладка участков на отрезке [a, b] полосы: без зеркала, случайный порядок и сдвиг начала,
    /// внахлест 0,55 F (следующий участок лежит сверху, край — по ломаной между ветками).
    private func layoutSegment(from a: CGFloat, to b: CGFloat, endAtStart: Bool, endAtEnd: Bool, ov: CGFloat, overlapPt: CGFloat,
                               body: CALayer, glow: CALayer, wide: CALayer, contact: CALayer,
                               contactOff: CGPoint, wideOff: CGPoint, sOffset: CGFloat, scale: CGFloat, shadowRange: (CGFloat, CGFloat)) {
        let strips = pieces.strips
        guard !strips.isEmpty else { return }
        let endP = pieces.end
        let endW = CGFloat(endP?.info.width ?? 0) * k
        let segBody = body
        // у Dock участки не должны вылезать за естественный конец ветки: последний сдвигаем назад
        let hi = endAtEnd ? b - endW * 0.35 : 1e9
        func shadowOK(_ r: CGRect) -> Bool { r.midX > shadowRange.0 && r.midX < shadowRange.1 }
        var x = endAtStart ? a + endW - overlapPt : a - CGFloat(rng.next()) * CGFloat(strips[0].info.width) * k * 0.5
        let limit = endAtEnd ? b - endW + overlapPt : b
        var prev = -1
        while x < limit {
            var i = Int(rng.next() * Double(strips.count)) % strips.count
            if strips.count > 1 && i == prev { i = (i + 1) % strips.count }
            prev = i
            let p = strips[i]
            let w = CGFloat(p.info.width) * k
            if x + w > hi { x = hi - w }
            let sy = CGFloat(0.96 + rng.next() * 0.06)               // легкая волна по толщине
            let rect = CGRect(x: x, y: ov * 0, width: w, height: F * sy)
            placePiece(p, rect: rect, flipX: false, body: segBody, glow: glow, wide: wide, contact: contact,
                       contactOff: contactOff, wideOff: wideOff, scale: scale, sFor: { px, _ in sOffset + px }, shadow: shadowOK(rect),
                       gate: true)
            if x + w >= hi { break }
            x += w - overlapPt
        }
        if let e = endP {
            if endAtEnd {
                placePiece(e, rect: CGRect(x: b - endW, y: 0, width: endW, height: F), flipX: false, body: body, glow: glow,
                           wide: wide, contact: contact, contactOff: contactOff, wideOff: wideOff, scale: scale,
                           sFor: { px, _ in sOffset + px })
            }
            if endAtStart {
                // зеркальная копия конца — единственное место, где зеркало допустимо
                placePiece(e, rect: CGRect(x: a, y: 0, width: endW, height: F), flipX: true, body: body, glow: glow,
                           wide: wide, contact: contact, contactOff: contactOff, wideOff: wideOff, scale: scale,
                           sFor: { px, _ in sOffset + px }, below: true)
            }
        }
    }

    /// Одна деталь: тени, отсвет, база и свет. rect — в координатах контейнера (y вниз от внешней линии).
    private func placePiece(_ p: Piece, rect: CGRect, flipX: Bool, body: CALayer, glow: CALayer, wide: CALayer, contact: CALayer,
                            contactOff: CGPoint, wideOff: CGPoint, scale: CGFloat,
                            sFor: (CGFloat, CGFloat) -> CGFloat, below: Bool = false, shadow: Bool = true, gate: Bool = false) {
        let kx = rect.width / CGFloat(p.info.width), ky = rect.height / CGFloat(p.info.height)
        let tf = flipX ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        @discardableResult func layer(_ img: CGImage, pad: CGFloat, off: CGPoint, in g: CALayer) -> CALayer {
            let l = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: rect.width + 2 * pad * kx, height: rect.height + 2 * pad * ky)
            l.position = CGPoint(x: rect.midX + off.x, y: rect.midY + off.y)
            l.setAffineTransform(tf)
            l.contents = img
            l.contentsGravity = .resize
            l.contentsScale = scale
            l.minificationFilter = .trilinear
            g.addSublayer(l)
            return l
        }
        if baking { layer(p.glow, pad: CGFloat(p.info.glowPad), off: .zero, in: glow) }
        if baking && shadow {    // под угловыми деталями тень не дублируем
            layer(p.shadowWide, pad: CGFloat(p.info.shadowPad), off: wideOff, in: wide)
            layer(p.shadowContact, pad: CGFloat(p.info.shadowPad), off: contactOff, in: contact)
        }

        let holder = CALayer()
        holder.bounds = CGRect(x: 0, y: 0, width: rect.width, height: rect.height)
        holder.position = CGPoint(x: rect.midX, y: rect.midY)
        holder.setAffineTransform(tf)
        if below { body.insertSublayer(holder, at: 0) } else { body.addSublayer(holder) }
        if baking {
            let base = CALayer()
            base.frame = holder.bounds
            base.contents = p.base
            base.contentsGravity = .resize
            base.contentsScale = scale
            base.minificationFilter = .trilinear
            holder.addSublayer(base)
            curBases.append(base)
        }
        // свет: сначала все «тела» (ember), сверху ядра
        // У всех огней детали одна картинка (атлас), слой показывает свой прямоугольник: без копии на каждый огонь
        let bodies = p.lights, coreAtlas = light ? p.lightCores : bodies
        var embers: [CALayer] = []
        // seed меняет только мерцание: раскладка веток и огней на всех экранах одна
        let famBase = Int(rng.next() * 1e6) &+ (seed & 0xFFFF) &* 7919
        let shift = Double(seed & 0xFFFF) * 0.618034
        for (i, sp) in p.info.sprites.enumerated() {
            // Повтор участков: на прямых участках ~8% ламп не горят, у каждого участка свой рисунок
            if gate && rng.next() < 0.08 { continue }
            let r = sp.ember, rc = light ? sp.lcore : sp.core
            let off = (light ? sp.lcoreOff : sp.coreOff) ?? [0, 0]
            let fr = CGRect(x: CGFloat(sp.origin[0]) * kx, y: CGFloat(sp.origin[1]) * ky,
                            width: CGFloat(r[2]) * kx, height: CGFloat(r[3]) * ky)
            let e = CALayer(); e.frame = fr; e.contents = bodies; e.contentsRect = Piece.unit(r, in: bodies); e.contentsGravity = .resize; e.contentsScale = scale
            e.allowsGroupOpacity = false     // без внеэкранного прохода: ядро и тело гаснут вместе, без группового слоя
            // ядро — подслой тела: один анимируемый слой на огонь (нагрузка)
            let c = CALayer(); c.frame = CGRect(origin: CGPoint(x: CGFloat(off[0]) * kx, y: CGFloat(off[1]) * ky), size: CGSize(width: CGFloat(rc[2]) * kx, height: CGFloat(rc[3]) * ky))
            e.addSublayer(c)
            c.contents = coreAtlas; c.contentsRect = Piece.unit(rc, in: coreAtlas); c.contentsGravity = .resize; c.contentsScale = scale
            embers.append(e)
            let lx = flipX ? rect.width - CGFloat(sp.x) * kx : CGFloat(sp.x) * kx
            units.append(LightUnit(core: c, ember: e, s: sFor(rect.minX + lx, rect.minY + CGFloat(sp.y) * ky),
                                   family: famBase + sp.family, j: (rng.next() + shift).truncatingRemainder(dividingBy: 1), g: Float(0.88 + rng.next() * 0.12),
                                   ch: (wireIndex + (flipX ? p.info.sprites.count - 1 - i : i)) % 4))
        }
        // яркость из настроек — только тела и ореолы; ядра всегда непрозрачные (иначе сереют)
        let lights = CALayer()
        lights.frame = holder.bounds
        lights.allowsGroupOpacity = false
        holder.addSublayer(lights)
        embers.forEach { lights.addSublayer($0) }
        wireIndex += p.info.sprites.count
        lightHolders.append(lights)
        curLights.append(lights)
    }

    // MARK: запекание

    /// Все, от чего зависят картинки окна. Положение экрана сюда не входит. Состояние генератора задает порядок веток.
    private func bakeKey(_ shape: String, size: CGSize) -> String {
        "\(model)|\(light)|\(F)|\(k)|\(display.scale)|\(colorTag)|\(size.width)x\(size.height)|\(rng.state)|\(shape)"
    }

    private func begin(_ key: String) -> BakedPanel? {
        let ready = BakeCache.find(key)
        baking = ready == nil
        if baking { pieces.loadSources() }
        return ready
    }

    /// Запекает статичное содержимое окна (тени и хвою) в одну картинку или берет готовую. Свет и отсвет остаются слоями.
    private func finish(_ ready: BakedPanel?, key: String, root: CALayer, size: CGSize, scale: CGFloat, glow: CALayer, shadows: [CALayer],
                        corner: Bool = false) -> BakedPanel {
        let result: BakedPanel
        if let ready { result = ready } else {
            // отсвет размытый, полное разрешение не нужно: картинка 1x
            curLights.forEach { $0.isHidden = true }
            let g = render(root, only: glow, size: size, scale: 1)
            glow.isHidden = true
            let body = render(root, only: nil, size: size, scale: scale)
            result = BakedPanel(body: body.map { corner ? BakedPanel.split($0) : [.init(image: $0, rect: BakedPanel.whole, area: BakedPanel.whole)] } ?? [], glow: g)
            curLights.forEach { $0.isHidden = false }
            BakeCache.store(key, result)
        }
        baked.append(result)
        ([glow] + shadows).forEach { $0.removeFromSuperlayer() }
        curBases.forEach { $0.contents = nil; $0.removeFromSuperlayer() }
        curBases = []; curLights = []
        let b = root.bounds
        for part in result.body {
            let l = CALayer()
            let at = part.place(in: b.size, scale: scale)
            l.frame = at.frame
            l.contents = part.image
            l.contentsRect = at.crop
            l.contentsScale = scale
            root.insertSublayer(l, at: 0)
        }
        return result
    }

    /// Рисует окно или один его контейнер в картинку с цветовым пространством экрана.
    private func render(_ root: CALayer, only: CALayer?, size: CGSize, scale: CGFloat) -> CGImage? {
        let w = Int((size.width * scale).rounded()), h = Int((size.height * scale).rounded())
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: display.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: Assets.nativeBitmapInfo) else { return nil }
        let others = only.map { o in (root.sublayers ?? []).filter { $0 !== o } } ?? []
        let was = others.map(\.isHidden)
        others.forEach { $0.isHidden = true }
        ctx.scaleBy(x: scale, y: scale)
        root.render(in: ctx)
        for (l, h) in zip(others, was) { l.isHidden = h }
        return ctx.makeImage()
    }

    /// Нарезает картинку отсвета на корзины ~260 pt вдоль края; корзине достаются огни в ее пределах и на полкорзины вокруг.
    private func addGlowBuckets(root: CALayer, image: CGImage, size: CGSize, alongX: Bool,
                                members: [(Int, CGFloat)], single: Bool = false) {
        let holder = CALayer()
        holder.frame = root.bounds
        holder.allowsGroupOpacity = false
        root.insertSublayer(holder, at: 0)      // под хвоей и тенями, как и был отсвет
        glowHolders.append(holder)
        let length = alongX ? size.width : size.height
        let n = single ? 1 : max(1, Int((length / 260).rounded()))
        let bw = length / CGFloat(n)
        let gs = CGFloat(image.width) / max(1, size.width)
        for i in 0..<n {
            let a = CGFloat(i) * bw, b = a + bw
            let r = alongX ? CGRect(x: a, y: 0, width: bw, height: size.height) : CGRect(x: 0, y: a, width: size.width, height: bw)
            // CGImage считает строки сверху, слой — снизу
            let crop = CGRect(x: r.minX * gs, y: (size.height - r.maxY) * gs, width: r.width * gs, height: r.height * gs).integral
            guard let img = image.cropping(to: crop) else { continue }
            let l = CALayer()
            l.frame = r
            l.contents = img
            l.contentsGravity = .resize
            l.contentsScale = gs
            holder.addSublayer(l)
            let ids = members.filter { single || ($0.1 >= a - bw * 0.5 && $0.1 <= b + bw * 0.5) }.map(\.0)
            if !ids.isEmpty { glowBuckets.append(GlowBucket(layer: l, members: ids)) }
        }
    }

    func setVisible(_ visible: Bool, animated: Bool, duration: Double = 0.4) {
        for p in panels {
            if visible {
                p.orderFrontRegardless()
                p.ignoresMouseEvents = true
            }
            if animated {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = duration
                    p.animator().alphaValue = visible ? 1 : 0
                }, completionHandler: { [weak self] in
                    // за время ухода гирлянду могли показать снова: решает текущее состояние, а не то, что было при вызове
                    if !visible, self?.suppressed ?? true { p.orderOut(nil) }
                })
            } else {
                p.alphaValue = visible ? 1 : 0
                if !visible { p.orderOut(nil) }
            }
        }
    }

    func close() { panels.forEach { $0.orderOut(nil); $0.close() } }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }
}
