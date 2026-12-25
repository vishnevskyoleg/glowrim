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
    private(set) var lightHolders: [CALayer] = []
    private var curBases: [CALayer] = []        // базы текущей панели (запекаются)
    private var curLights: [CALayer] = []       // свет текущей панели (не запекается)
    private var wireIndex = 0                   // сквозной номер огня вдоль провода → канал «через один»
    private var topPanels: [(GarlandPanel, NSRect)] = []
    private(set) var topUp = false

    /// Верхняя гирлянда наполовину уезжает под строку меню (окно развернуто до верха) и возвращается.
    /// animated: false — для только что пересобранного экрана: он сразу встает так, как стоял прежний.
    func slideTop(up: Bool, animated: Bool = true) {
        guard up != topUp else { return }
        topUp = up
        for (p, frame) in topPanels {
            var r = frame
            // под строкой меню остаются только кончики иголок (~15 pt), вкладки браузера свободны
            if up { r.origin.y += max(0, (F * 0.92 - 15).rounded()) }
            if !animated { p.setFrame(r, display: false); continue }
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
        // у углов ветки, тени и отсвет обрываются под угловой деталью
        let clip = CGRect(x: max(st.clipFrom, 0), y: 0, width: min(st.clipTo, length) - max(st.clipFrom, 0), height: Dc)
        for c in [glowC, wideC, contactC, bodyC] {
            c.masksToBounds = true
            c.bounds = clip
            c.anchorPoint = CGPoint(x: (length / 2 - clip.minX) / clip.width, y: 0.5)
        }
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
        let key = bakeKey(stripShape(st), size: frame.size)
        let ready = begin(key)
        for seg in st.segments {
            layoutSegment(seg, strip: st, body: bodyC, glow: glowC, wide: wideC, contact: contactC,
                          contactOff: contactOff, wideOff: wideOff, scale: scale)
        }
        contactC.opacity = light ? 0.45 : 0.40
        wideC.opacity = light ? 0.20 : 0.24
        glowC.opacity = light ? 0.4 : 1.0
        // Отсвет — отдельной картинкой, нарезанной на корзины вдоль края: корзина мигает с ближними огнями.
        // Тени и хвоя по-прежнему одна картинка на панель; анимируются огни и 4–8 корзин отсвета.
        let images = finish(ready, key: key, root: root, size: frame.size, scale: scale, glow: glowC, shadows: [wideC, contactC])
        bodyC.masksToBounds = false      // хвоя уже запечена, живым слоям огней обрезка не нужна
        if let glowImg = images.glow {
            let alongX = angle == 0 || angle == .pi
            func axis(_ s: CGFloat) -> CGFloat {      // позиция огня вдоль панели (x или y панели)
                let px = s - sOffset
                return (angle == .pi || angle == -.pi / 2) ? length - px : px
            }
            addGlowBuckets(root: root, baked: images, image: glowImg, size: frame.size, alongX: alongX,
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
        if settings.notchLights, hostsSign, let notch = GarlandLayout.notchSpan(display) {
            let nh = display.safeTop
            let nx0 = notch.lowerBound, nx1 = notch.upperBound
            let pad: CGFloat = 26
            let frame = NSRect(x: f.minX + nx0 - pad, y: f.maxY - nh - pad, width: nx1 - nx0 + 2 * pad, height: nh + pad)
            let p = GarlandPanel(frame: frame, level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1))
            p.alphaValue = 0
            let root = p.contentView!.layer!
            root.contentsScale = scale
            let lights = CALayer(); lights.frame = root.bounds; lights.allowsGroupOpacity = false
            root.addSublayer(lights)
            let rad: CGFloat = 10
            let (coreImg, emberImg) = NotchArt.images(scale: scale)
            for (i, pt) in GarlandLayout.notchLamps(width: nx1 - nx0, height: nh, pad: pad).enumerated() {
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
                           sFor: { x, y in
                               let s = sBase + (x > y ? x : -y)
                               return s < 0 ? s + perimeter : s      // левый верхний угол: левое плечо — конец круга
                           })
                contactC.opacity = light ? 0.45 : 0.40
                wideC.opacity = light ? 0.20 : 0.24
                glowC.opacity = light ? 0.4 : 1.0
                let images = finish(ready, key: key, root: root, size: frame.size, scale: scale, glow: glowC, shadows: [wideC, contactC], corner: true)
                if let glowImg = images.glow {      // угол — одна корзина на все его огни
                    addGlowBuckets(root: root, baked: images, image: glowImg, size: frame.size, alongX: true,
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

    /// Участки одного отрезка. Порядок, нахлест и повтор решает GarlandLayout.weave, здесь только слои.
    private func layoutSegment(_ seg: GarlandLayout.Segment, strip st: GarlandLayout.Strip,
                               body: CALayer, glow: CALayer, wide: CALayer, contact: CALayer,
                               contactOff: CGPoint, wideOff: CGPoint, scale: CGFloat) {
        let items: [(piece: Piece, rect: CGRect, at: GarlandLayout.Placement)] =
            GarlandLayout.weave(seg, metrics: pieces.metrics, k: k, thickness: F, random: { rng.next() }).compactMap { it in
                guard let p = it.piece.map({ pieces.strips[$0] }) ?? pieces.end else { return nil }
                return (p, CGRect(x: it.x, y: 0, width: it.width, height: it.height), it)
            }
        for (n, it) in items.enumerated() where it.rect.maxX > st.clipFrom && it.rect.minX < st.clipTo {
            let above = items[(n + 1)...].filter { $0.rect.minX < it.rect.maxX }
            placePiece(it.piece, rect: it.rect, flipX: it.at.flip, body: body, glow: glow, wide: wide, contact: contact,
                       contactOff: contactOff, wideOff: wideOff, scale: scale, sFor: { px, _ in st.sOffset + px },
                       gate: it.at.thinned,
                       lampHidden: { p in
                           // под угловой деталью светит она сама; лампа под хвоей соседнего участка не видна
                           p.x < st.lampsFrom || p.x > st.lampsTo || above.contains {
                               let u = (p.x - $0.rect.minX) / $0.rect.width
                               return $0.piece.covers($0.at.flip ? 1 - u : u, p.y / $0.rect.height)
                           }
                       })
        }
    }

    /// Одна деталь: тени, отсвет, база и свет. rect — в координатах контейнера (y вниз от внешней линии).
    private func placePiece(_ p: Piece, rect: CGRect, flipX: Bool, body: CALayer, glow: CALayer, wide: CALayer, contact: CALayer,
                            contactOff: CGPoint, wideOff: CGPoint, scale: CGFloat,
                            sFor: (CGFloat, CGFloat) -> CGFloat, gate: Bool = false,
                            lampHidden: (CGPoint) -> Bool = { _ in false }) {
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
        if baking {
            layer(p.glow, pad: CGFloat(p.info.glowPad), off: .zero, in: glow)
            layer(p.shadowWide, pad: CGFloat(p.info.shadowPad), off: wideOff, in: wide)
            layer(p.shadowContact, pad: CGFloat(p.info.shadowPad), off: contactOff, in: contact)
        }

        let holder = CALayer()
        holder.bounds = CGRect(x: 0, y: 0, width: rect.width, height: rect.height)
        holder.position = CGPoint(x: rect.midX, y: rect.midY)
        holder.setAffineTransform(tf)
        body.addSublayer(holder)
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
            let lx = flipX ? rect.width - CGFloat(sp.x) * kx : CGFloat(sp.x) * kx
            if lampHidden(CGPoint(x: rect.minX + lx, y: rect.minY + CGFloat(sp.y) * ky)) { continue }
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

    /// Все поля полосы, кроме места экрана и отсчета фазы: от них картинка не зависит.
    private func stripShape(_ st: GarlandLayout.Strip) -> String {
        var q = st
        q.frame.origin = .zero
        q.sOffset = 0
        return "\(q)|\(layout.overlap)"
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
    private func addGlowBuckets(root: CALayer, baked: BakedPanel, image: CGImage, size: CGSize, alongX: Bool,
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
            guard let img = baked.glowPart(crop) else { continue }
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
        // show снимает гашение волной и возвращает экран в такт, hide перестает считать его огни
        if visible { LightDriver.shared.show(key: self) } else { LightDriver.shared.hide(key: self) }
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
