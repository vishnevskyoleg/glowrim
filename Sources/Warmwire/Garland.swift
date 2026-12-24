import AppKit
import QuartzCore

// MARK: - Окно-панель

final class GarlandPanel: NSPanel {
    init(frame: NSRect, level: NSWindow.Level) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true          // клики проходят насквозь
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        sharingType = .readOnly            // попадает в скриншоты и запись экрана (для роликов)
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isExcludedFromWindowsMenu = true   // гирлянда не попадает в меню «Окно»
        setAccessibilityElement(false)     // и не мешает VoiceOver
        let v = NSView(frame: NSRect(origin: .zero, size: frame.size))
        v.wantsLayer = true
        v.layer = CALayer()
        v.layer?.masksToBounds = true
        contentView = v
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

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

/// Геометрия Dock (без разрешений): сторона, видимость и оценка ширины по настройкам Dock.
struct DockInfo {
    var side: Int = -1        // 0 низ, 1 лево, 2 право, -1 нет/скрыт
    var length: CGFloat = 0   // ширина вдоль края, pt

    static func read(screen: NSScreen) -> DockInfo {
        let f = screen.frame, v = screen.visibleFrame
        var info = DockInfo()
        if v.minY - f.minY > 1 { info.side = 0 } else if v.minX - f.minX > 1 { info.side = 1 } else if f.maxX - v.maxX > 1 { info.side = 2 }
        guard info.side >= 0, let d = UserDefaults(suiteName: "com.apple.dock") else { return info }
        let tile = CGFloat(d.double(forKey: "tilesize") > 0 ? d.double(forKey: "tilesize") : 48)
        let pa = d.array(forKey: "persistent-apps") ?? []
        let po = d.array(forKey: "persistent-others") ?? []
        let ra = d.array(forKey: "recent-apps") ?? []
        let showRecents = d.object(forKey: "show-recents") as? Bool ?? true
        func bid(_ x: Any) -> String? { ((x as? [String: Any])?["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
        let pids = Set(pa.compactMap(bid))
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleIdentifier }
        let extra = Set(running.filter { !pids.contains($0) && $0 != "com.apple.finder" })
        let recents = showRecents ? ra.compactMap(bid).filter { !pids.contains($0) && !extra.contains($0) }.count : 0
        let icons = 1 + pa.count + extra.count + recents + po.count + 1      // Finder … корзина
        let separators = 1 + ((extra.count + recents) > 0 ? 1 : 0)
        info.length = CGFloat(icons) * tile * 1.04 + CGFloat(separators) * tile * 0.38 + tile * 0.4
        let along = info.side == 0 ? f.width : f.height
        info.length = min(info.length, along - 20)
        return info
    }
}

// MARK: - Гирлянда одного экрана

final class ScreenGarland {
    let screen: NSScreen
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
    /// Отсвет на экран: корзины по ~260 pt вдоль края, каждая мигает вместе с ближними огнями (разбор командой 24.12, п. 1).
    struct GlowBucket { let layer: CALayer; let members: [Int] }
    private(set) var glowBuckets: [GlowBucket] = []
    /// Контейнеры отсвета на панель: им ставится яркость из настроек, как и огням.
    private(set) var glowHolders: [CALayer] = []
    /// Области наведения указателя (экранные координаты) для полупрозрачности.
    private(set) var hoverRects: [(GarlandPanel, NSRect)] = []
    var suppressed = true
    var perimeter: CGFloat = 1

    private var pieces: ModelPieces!     // нужна только на время сборки, потом отпускаем (память)
    private let light: Bool
    private var rng: SplitMix
    private var F: CGFloat = 0
    private var k: CGFloat = 0

    init(screen: NSScreen, pieces: ModelPieces, settings: Settings, lightBackdrop: Bool, screenIndex: Int) {
        self.screen = screen
        self.pieces = pieces
        self.light = lightBackdrop
        rng = SplitMix(seed: UInt64(screenIndex + 1) &* 7919 &+ 17)
        build(settings: settings)
        self.pieces = nil
    }

    // MARK: геометрия

    private func build(settings: Settings) {
        let f = screen.frame, vis = screen.visibleFrame
        let scale = screen.backingScaleFactor
        let W = f.width, Hs = f.height
        // строка меню (и вырез камеры внутри нее) — высоту берем из системы
        let menuH = max(f.maxY - vis.maxY, screen.safeAreaInsets.top)
        F = (Hs * settings.thickness.fraction).rounded()           // полная толщина, кончик–кончик
        k = F / pieces.hOut                                         // pt на px детали
        let margin: CGFloat = 44                                    // запас под ореол, отсвет и тень
        // Как на эскизе: тело в экране, за край уходят только кончики иголок.
        let ovTop = (0.08 * F).rounded(), ovSide = (0.04 * F).rounded(), ovBottom = (0.10 * F).rounded()
        let dock = DockInfo.read(screen: screen)
        let topY = Hs - menuH                                       // низ строки меню (локально)
        let sides = settings.effectiveEdges
        let cornerP = pieces.corner
        let armPt = CGFloat(cornerP?.info.arm ?? 0) * k
        let ovPt = CGFloat(pieces.strips.first?.info.overlap ?? 120) * k

        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)   // ниже Dock и строки меню, выше окон

        // Какие края и углы есть. Под Dock гирлянда не идет: если Dock внизу перекрывает угол,
        // нижний угол убираем, а боковая заканчивается естественным концом ветки над Dock.
        let hasTop = sides.top, hasBottom = sides.bottom
        let dockH = vis.minY - f.minY
        let dx0 = W / 2 - dock.length / 2, dx1 = W / 2 + dock.length / 2
        let leftBlocked = dock.side == 0 && dx0 < F + margin
        let rightBlocked = dock.side == 0 && dx1 > W - F - margin
        let cTL = hasTop, cTR = hasTop
        let cBL = hasBottom && !leftBlocked, cBR = hasBottom && !rightBlocked
        let lenTop = W, lenSide = topY
        perimeter = (hasTop ? lenTop : 0) + 2 * lenSide + (hasBottom ? lenTop : 0)
        let dockGap: CGFloat = 9

        func sidePanel(_ frame: NSRect, center: CGPoint, angle: CGFloat, length: CGFloat, ov: CGFloat,
                       segments: [(CGFloat, CGFloat, Bool, Bool)], sOffset: CGFloat, maskRange: (CGFloat, CGFloat)) {
            let p = GarlandPanel(frame: frame, level: level)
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
            for seg in segments {
                layoutSegment(from: seg.0, to: seg.1, endAtStart: seg.2, endAtEnd: seg.3, ov: ov, overlapPt: ovPt,
                              body: bodyC, glow: glowC, wide: wideC, contact: contactC,
                              contactOff: contactOff, wideOff: wideOff, sOffset: sOffset, scale: scale, shadowRange: maskRange)
            }
            contactC.opacity = light ? 0.45 : 0.40
            wideC.opacity = light ? 0.20 : 0.24
            glowC.opacity = light ? 0.4 : 1.0
            // Отсвет — отдельной картинкой, нарезанной на корзины вдоль края: корзина мигает с ближними огнями.
            // Тени и хвоя по-прежнему одна картинка на панель; анимируются огни и 4–8 корзин отсвета.
            let glowImg = renderAlone(root: root, keep: glowC, size: frame.size)
            flatten(root: root, size: frame.size, scale: scale, statics: [glowC, wideC, contactC])
            if let glowImg {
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

        // --- верх
        if hasTop {
            let topDepth = F - ovTop + margin
            sidePanel(NSRect(x: f.minX, y: f.minY + topY - topDepth, width: W, height: topDepth),
                      center: CGPoint(x: W / 2, y: topDepth + ovTop - (F + margin + ovTop) / 2),
                      angle: 0, length: W, ov: ovTop,
                      segments: [(cTL ? armPt - ovPt : -ovPt, cTR ? W - armPt + ovPt : W + ovPt, false, false)], sOffset: 0,
                      maskRange: (cTL ? armPt * 0.7 : -1e4, cTR ? W - armPt * 0.7 : 1e4))
        }
        // --- бока
        let sideDepth = F - ovSide + margin
        do {
            // правая: x полосы — расстояние от верха вниз
            let start: CGFloat = cTR ? armPt - ovPt : -ovPt
            var seg: [(CGFloat, CGFloat, Bool, Bool)]
            if cBR { seg = [(start, lenSide - armPt + ovPt, false, false)] }
            else if rightBlocked { seg = [(start, lenSide - dockH - dockGap, false, true)] }
            else { seg = [(start, lenSide + ovPt, false, false)] }
            if dock.side == 2 { seg = dockSplit(seg[0], center: lenSide - (vis.midY - f.minY), dockLen: dock.length) }
            sidePanel(NSRect(x: f.maxX - sideDepth, y: f.minY, width: sideDepth, height: lenSide),
                      center: CGPoint(x: sideDepth + ovSide - (F + margin + ovSide) / 2, y: lenSide / 2),
                      angle: -.pi / 2, length: lenSide, ov: ovSide, segments: seg, sOffset: hasTop ? lenTop : 0,
                      maskRange: (cTR ? armPt * 0.7 : -1e4, cBR ? lenSide - armPt * 0.7 : 1e4))
        }
        do {
            // левая: x полосы — расстояние от низа вверх
            let end: CGFloat = cTL ? lenSide - armPt + ovPt : lenSide + ovPt
            var seg: [(CGFloat, CGFloat, Bool, Bool)]
            if cBL { seg = [(armPt - ovPt, end, false, false)] }
            else if leftBlocked { seg = [(dockH + dockGap, end, true, false)] }
            else { seg = [(-ovPt, end, false, false)] }
            if dock.side == 1 { seg = dockSplit(seg[0], center: vis.midY - f.minY, dockLen: dock.length) }
            sidePanel(NSRect(x: f.minX, y: f.minY, width: sideDepth, height: lenSide),
                      center: CGPoint(x: -ovSide + (F + margin + ovSide) / 2, y: lenSide / 2),
                      angle: .pi / 2, length: lenSide, ov: ovSide, segments: seg,
                      sOffset: (hasTop ? lenTop : 0) + lenSide + (hasBottom ? lenTop : 0),
                      maskRange: (cBL ? armPt * 0.7 : -1e4, cTL ? lenSide - armPt * 0.7 : 1e4))
        }
        // --- низ (x полосы — справа налево)
        if hasBottom {
            let bDepth = F - ovBottom + margin
            var seg: [(CGFloat, CGFloat, Bool, Bool)] = [(cBR ? armPt - ovPt : -ovPt, cBL ? W - armPt + ovPt : W + ovPt, false, false)]
            if dock.side == 0 { seg = dockSplit(seg[0], center: W - (vis.midX - f.minX), dockLen: dock.length) }
            if !seg.isEmpty {
                sidePanel(NSRect(x: f.minX, y: f.minY, width: W, height: bDepth),
                          center: CGPoint(x: W / 2, y: -ovBottom + (F + margin + ovBottom) / 2),
                          angle: .pi, length: W, ov: ovBottom, segments: seg, sOffset: (hasTop ? lenTop : 0) + lenSide,
                          maskRange: (cBR ? armPt * 0.7 : -1e4, cBL ? W - armPt * 0.7 : 1e4))
            }
        }

        // --- надпись под вырезом камеры (только главный экран, когда есть верхняя гирлянда)
        if hasTop, screen == ScreenGarland.notchScreen, let name = settings.sign.assetName, let art = SignArt(name: name) {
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
        if settings.notchLights, screen == ScreenGarland.notchScreen, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea,
           r.minX - l.maxX > 40 {
            let nh = screen.safeAreaInsets.top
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
        if let corner = cornerP {
            let S = CGFloat(corner.info.width) * k
            let pc = S + margin
            let ovc = (ovTop + ovSide) / 2
            var corners: [(NSRect, CGPoint, CGFloat, CGFloat)] = []
            if cTL { corners.append((NSRect(x: f.minX, y: f.minY + topY - pc, width: pc, height: pc), CGPoint(x: -ovSide, y: pc + ovTop), 0, 0)) }
            if cTR { corners.append((NSRect(x: f.maxX - pc, y: f.minY + topY - pc, width: pc, height: pc), CGPoint(x: pc + ovSide, y: pc + ovTop), -.pi / 2, lenTop)) }
            if cBR { corners.append((NSRect(x: f.maxX - pc, y: f.minY, width: pc, height: pc), CGPoint(x: pc + ovSide, y: -ovBottom), .pi, lenTop + lenSide)) }
            if cBL { corners.append((NSRect(x: f.minX, y: f.minY, width: pc, height: pc), CGPoint(x: -ovSide, y: -ovBottom), .pi / 2, lenTop + lenSide + lenTop)) }
            _ = ovc
            for (frame, anchorPt, angle, sBase) in corners {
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
                placePiece(corner, rect: rect, flipX: false, body: bodyC, glow: glowC, wide: wideC, contact: contactC,
                           contactOff: toLocal(1.0, -2.5), wideOff: toLocal(2.5, -7.0), scale: scale,
                           sFor: { x, y in sBase + (x > y ? x : -y) })
                contactC.opacity = light ? 0.45 : 0.40
                wideC.opacity = light ? 0.20 : 0.24
                glowC.opacity = light ? 0.4 : 1.0
                let glowImg = renderAlone(root: root, keep: glowC, size: frame.size)
                flatten(root: root, size: frame.size, scale: scale, statics: [glowC, wideC, contactC])
                if let glowImg {      // угол — одна корзина на все его огни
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

    /// Разрыв под Dock: сегмент делится на два, у Dock — естественные концы веток и зазор ~9 pt.
    private func dockSplit(_ seg: (CGFloat, CGFloat, Bool, Bool), center: CGFloat, dockLen: CGFloat) -> [(CGFloat, CGFloat, Bool, Bool)] {
        let gap: CGFloat = 9
        let a = center - dockLen / 2 - gap, b = center + dockLen / 2 + gap
        var out: [(CGFloat, CGFloat, Bool, Bool)] = []
        if a > seg.0 + 60 { out.append((seg.0, a, seg.2, true)) }
        if b < seg.1 - 60 { out.append((b, seg.1, true, seg.3)) }
        return out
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
        layer(p.glow, pad: CGFloat(p.info.glowPad), off: .zero, in: glow)
        if shadow {    // под угловыми деталями тень не дублируем
            layer(p.shadowWide, pad: CGFloat(p.info.shadowPad), off: wideOff, in: wide)
            layer(p.shadowContact, pad: CGFloat(p.info.shadowPad), off: contactOff, in: contact)
        }

        let holder = CALayer()
        holder.bounds = CGRect(x: 0, y: 0, width: rect.width, height: rect.height)
        holder.position = CGPoint(x: rect.midX, y: rect.midY)
        holder.setAffineTransform(tf)
        if below { body.insertSublayer(holder, at: 0) } else { body.addSublayer(holder) }
        let base = CALayer()
        base.frame = holder.bounds
        base.contents = p.base
        base.contentsGravity = .resize
        base.contentsScale = scale
        base.minificationFilter = .trilinear
        holder.addSublayer(base)
        curBases.append(base)
        // свет: сначала все «тела» (ember), сверху ядра
        var embers: [CALayer] = [], cores: [CALayer] = []
        let famBase = Int(rng.next() * 1e6)
        for (i, sp) in p.info.sprites.enumerated() {
            // Повтор участков: на прямых участках ~8% ламп не горят, у каждого участка свой рисунок (разбор 24.12, п. 8)
            if gate && rng.next() < 0.08 { continue }
            let r = sp.ember, rc = light ? sp.lcore : sp.core
            let off = (light ? sp.lcoreOff : sp.coreOff) ?? [0, 0]
            let fr = CGRect(x: CGFloat(sp.origin[0]) * kx, y: CGFloat(sp.origin[1]) * ky,
                            width: CGFloat(r[2]) * kx, height: CGFloat(r[3]) * ky)
            let e = CALayer(); e.frame = fr; e.contents = p.embers[i]; e.contentsGravity = .resize; e.contentsScale = scale
            e.allowsGroupOpacity = false     // без внеэкранного прохода: ядро и тело гаснут вместе, без группового слоя
            // ядро — подслой тела: один анимируемый слой на огонь (нагрузка)
            let c = CALayer(); c.frame = CGRect(origin: CGPoint(x: CGFloat(off[0]) * kx, y: CGFloat(off[1]) * ky), size: CGSize(width: CGFloat(rc[2]) * kx, height: CGFloat(rc[3]) * ky))
            e.addSublayer(c)
            c.contents = light ? p.lightCores[i] : p.cores[i]; c.contentsGravity = .resize; c.contentsScale = scale
            embers.append(e); cores.append(c)
            let lx = flipX ? rect.width - CGFloat(sp.x) * kx : CGFloat(sp.x) * kx
            units.append(LightUnit(core: c, ember: e, s: sFor(rect.minX + lx, rect.minY + CGFloat(sp.y) * ky),
                                   family: famBase + sp.family, j: rng.next(), g: Float(0.88 + rng.next() * 0.12),
                                   ch: (wireIndex + (flipX ? p.info.sprites.count - 1 - i : i)) % 4))
        }
        // яркость из настроек — только тела и ореолы; ядра всегда непрозрачные (иначе сереют)
        let lights = CALayer()
        lights.frame = holder.bounds
        lights.allowsGroupOpacity = false
        holder.addSublayer(lights)
        embers.forEach { lights.addSublayer($0) }
        wireIndex += p.info.sprites.count
        _ = cores
        lightHolders.append(lights)
        curLights.append(lights)
    }

    /// Экран с вырезом камеры (встроенный), даже если главным выбран внешний монитор; без выреза — главный экран.
    static var notchScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
    }

    /// Рисует только один контейнер панели (отсвет) в картинку 1x: отсвет размытый, полное разрешение не нужно (память).
    private func renderAlone(root: CALayer, keep: CALayer, size: CGSize) -> CGImage? {
        let gs: CGFloat = 1
        let w = Int((size.width * gs).rounded()), h = Int((size.height * gs).rounded())
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: screen.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: Assets.nativeBitmapInfo) else { return nil }
        let others = (root.sublayers ?? []).filter { $0 !== keep }
        let was = others.map(\.isHidden)
        others.forEach { $0.isHidden = true }
        ctx.scaleBy(x: gs, y: gs)
        root.render(in: ctx)
        for (l, h) in zip(others, was) { l.isHidden = h }
        keep.isHidden = true                    // в общую картинку панели отсвет больше не попадает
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

    /// Запекает статичное содержимое панели в одну картинку: тени и хвою. Свет и отсвет остаются слоями.
    private func flatten(root: CALayer, size: CGSize, scale: CGFloat, statics: [CALayer]) {
        curLights.forEach { $0.isHidden = true }
        let w = Int((size.width * scale).rounded()), h = Int((size.height * scale).rounded())
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: screen.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: Assets.nativeBitmapInfo) else { return }
        ctx.scaleBy(x: scale, y: scale)
        root.render(in: ctx)
        let img = ctx.makeImage()
        statics.forEach { $0.removeFromSuperlayer() }
        curBases.forEach { $0.contents = nil; $0.removeFromSuperlayer() }
        curLights.forEach { $0.isHidden = false }
        let l = CALayer()
        l.frame = root.bounds
        l.contents = img
        l.contentsScale = scale
        root.insertSublayer(l, at: 0)
        curBases = []; curLights = []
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
                }, completionHandler: {
                    if !visible && p.alphaValue == 0 { p.orderOut(nil) }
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


/// Полупрозрачность только участка под указателем (~300 pt вдоль края): маска панели с мягкой «ямой».
final class HoverMask {
    let root: CALayer
    let alongX: Bool
    private let mask = CALayer()
    private let a = CALayer(), b = CALayer()
    private let hole = CAGradientLayer()
    private(set) var active = false
    static let width: CGFloat = 300

    init(root: CALayer, alongX: Bool) {
        self.root = root
        self.alongX = alongX
        mask.frame = root.bounds
        for l in [a, b] { l.backgroundColor = NSColor.white.cgColor; mask.addSublayer(l) }
        hole.startPoint = alongX ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0)
        hole.endPoint = alongX ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 1)
        hole.locations = [0, 0.3, 0.7, 1]
        hole.colors = Array(repeating: NSColor.white.cgColor, count: 4)
        mask.addSublayer(hole)
    }

    /// p — точка в координатах панели.
    func show(at p: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let W = HoverMask.width, sz = root.bounds.size
        if alongX {
            let x0 = min(max(p.x - W / 2, -W), sz.width)
            a.frame = CGRect(x: -10, y: 0, width: max(0, x0 + 10), height: sz.height)
            hole.frame = CGRect(x: x0, y: 0, width: W, height: sz.height)
            b.frame = CGRect(x: x0 + W, y: 0, width: max(0, sz.width - x0 - W + 10), height: sz.height)
        } else {
            let y0 = min(max(p.y - W / 2, -W), sz.height)
            a.frame = CGRect(x: 0, y: -10, width: sz.width, height: max(0, y0 + 10))
            hole.frame = CGRect(x: 0, y: y0, width: sz.width, height: W)
            b.frame = CGRect(x: 0, y: y0 + W, width: sz.width, height: max(0, sz.height - y0 - W + 10))
        }
        if !active {
            mask.frame = root.bounds
            root.mask = mask
        }
        CATransaction.commit()
        if !active {
            active = true
            let dim = NSColor(white: 1, alpha: 0.25).cgColor, full = NSColor.white.cgColor
            let to = [full, dim, dim, full]
            let anim = CABasicAnimation(keyPath: "colors")
            anim.fromValue = hole.presentation()?.colors ?? hole.colors
            anim.toValue = to
            anim.duration = 0.2
            hole.colors = to
            hole.add(anim, forKey: "fade")
        }
    }

    func hide() {
        guard active else { return }
        active = false
        let full = Array(repeating: NSColor.white.cgColor, count: 4)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, !self.active else { return }
            self.root.mask = nil
        }
        let anim = CABasicAnimation(keyPath: "colors")
        anim.fromValue = hole.presentation()?.colors ?? hole.colors
        anim.toValue = full
        anim.duration = 0.35
        hole.colors = full
        hole.add(anim, forKey: "fade")
        CATransaction.commit()
    }
}


/// Картинки огня для контура выреза: белое ядро и теплый ореол (рисуются в коде, без ресурсов).
enum NotchArt {
    static func images(scale: CGFloat) -> (CGImage, CGImage) {
        func radial(_ size: Int, _ stops: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)]) -> CGImage {
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                bitmapInfo: Assets.nativeBitmapInfo)!
            let colors = stops.map { CGColor(srgbRed: $0.1, green: $0.2, blue: $0.3, alpha: $0.4) } as CFArray
            let g = CGGradient(colorsSpace: cs, colors: colors, locations: stops.map { $0.0 })!
            let c = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) / 2, options: [])
            return ctx.makeImage()!
        }
        let core = radial(Int(4.4 * scale * 2), [(0, 1, 0.99, 0.93, 1), (0.6, 1, 0.94, 0.75, 1), (1, 1, 0.85, 0.55, 0)])
        let ember = radial(Int(20 * scale), [(0, 1, 0.78, 0.45, 0.55), (0.35, 1, 0.66, 0.28, 0.22), (1, 1, 0.6, 0.2, 0)])
        return (core, ember)
    }
}
