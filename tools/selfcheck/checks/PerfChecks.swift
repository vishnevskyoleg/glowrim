import AppKit

/// Память и общие картинки экранов. Окна создаются, но не показываются.
@MainActor func perfChecks() {
    Check.group("Скорость")
    splitChecks()

    Check.ok("нагрев: обычный и умеренный не включают экономию", !GarlandController.isHot(.nominal) && !GarlandController.isHot(.fair))
    Check.ok("нагрев: сильный включает экономию", GarlandController.isHot(.serious) && GarlandController.isHot(.critical))

    let assets = Assets(), settings = Settings()
    func build(_ d: DisplayInfo, seed: Int, model: String = "spruce", light: Bool = false) -> ScreenGarland {
        ScreenGarland(display: d, dock: DockInfo(), pieces: assets.pieces(for: model), settings: settings, lightBackdrop: light, hostsSign: false, seed: seed)
    }
    /// Картинки веток: верхние слои окон без огней.
    func bodies(_ g: ScreenGarland) -> [ObjectIdentifier] {
        g.panels.flatMap { p in (p.contentView!.layer!.sublayers ?? []).compactMap { l in l.contents.map { ObjectIdentifier($0 as AnyObject) } } }
    }
    let left = Fake.display("a", 1280, 720, main: true), twin = Fake.display("b", x: 1280, 1280, 720)
    weak var gone: ScreenGarland?
    weak var goneWindow: GarlandPanel?
    autoreleasepool {
        let a = build(left, seed: 0), alone = BakeCache.liveCount
        let b = build(twin, seed: 4711)
        Check.ok("два одинаковых экрана: картинки веток общие", !bodies(a).isEmpty && bodies(a) == bodies(b))
        Check.equal("второй такой же экран новых картинок не добавил", BakeCache.liveCount, alone)
        Check.equal("рамки второго экрана сдвинуты на его место", b.panels.map { $0.frame.minX - 1280 }, a.panels.map(\.frame.minX))
        Check.ok("мерцание у экранов разное", zip(a.units, b.units).contains { $0.j != $1.j })
        Check.ok("окна не показаны", (a.panels + b.panels).allSatisfy { !$0.isVisible })
        let c = build(Fake.display("c", 1280, 720, scale: 1), seed: 0)
        Check.ok("другой масштаб: свои картинки", Set(bodies(a)).isDisjoint(with: bodies(c)))
        let d = build(Fake.display("d", 720, 1280), seed: 0)
        Check.ok("другой размер: свои картинки", Set(bodies(a)).isDisjoint(with: bodies(d)))
        let e = build(left, seed: 0, light: true)
        Check.ok("светлый фон: свои картинки", Set(bodies(a)).isDisjoint(with: bodies(e)))
        gone = b; goneWindow = b.panels.first
        [a, b, c, d, e].forEach { $0.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        Check.ok("после сборки исходные картинки отпущены", assets.pieces(for: "spruce").all.allSatisfy { !$0.hasSources })
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    Check.ok("закрытая гирлянда освобождена", gone == nil)
    Check.ok("закрытое окно освобождено", goneWindow == nil)
    Check.equal("картинки закрытых гирлянд освобождены", BakeCache.liveCount, 0)
}

private func splitChecks() {
    func image(_ n: Int, _ fill: [CGRect]) -> CGImage {
        let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: Assets.nativeBitmapInfo)!
        c.setFillColor(CGColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)); fill.forEach { c.fill($0) }
        return c.makeImage()!
    }
    // ось y вверх: «Г» у каждого из четырех углов
    let corners: [(String, [CGRect])] = [
        ("слева сверху", [CGRect(x: 0, y: 70, width: 100, height: 30), CGRect(x: 0, y: 0, width: 30, height: 100)]),
        ("справа сверху", [CGRect(x: 0, y: 70, width: 100, height: 30), CGRect(x: 70, y: 0, width: 30, height: 100)]),
        ("справа снизу", [CGRect(x: 0, y: 0, width: 100, height: 30), CGRect(x: 70, y: 0, width: 30, height: 100)]),
        ("слева снизу", [CGRect(x: 0, y: 0, width: 100, height: 30), CGRect(x: 0, y: 0, width: 30, height: 100)])]
    for (name, fill) in corners {
        let parts = BakedPanel.split(image(100, fill))
        Check.equal("угол \(name): две части", parts.count, 2)
        let area = parts.reduce(0) { $0 + $1.rect.width * $1.rect.height }
        Check.ok("угол \(name): пустой квадрат вырезан, занято \(area)", abs(area - 0.51) < 0.001)
        let pixels = fill.allSatisfy { r in
            [CGPoint(x: r.minX + 1, y: r.minY + 1), CGPoint(x: r.maxX - 1, y: r.maxY - 1), CGPoint(x: r.midX, y: r.midY)].allSatisfy { p in
                parts.contains { $0.rect.contains(CGPoint(x: p.x / 100, y: p.y / 100)) }
            }
        }
        Check.ok("угол \(name): ветки не потеряны", pixels)
    }
    Check.equal("картинка без пустого угла остается целой", BakedPanel.split(image(100, [CGRect(x: 0, y: 0, width: 100, height: 100)])).count, 1)
    for part in BakedPanel.split(image(100, corners[0].1)) {
        let at = part.place(in: CGSize(width: 50.3, height: 50.3), scale: 2)
        let inner = [at.frame.minX, at.frame.minY, at.frame.maxX, at.frame.maxY].filter { $0 > 0 && $0 < 50.3 }
        Check.ok("стык стоит на целом пикселе", inner.allSatisfy { abs($0 * 2 - ($0 * 2).rounded()) < 1e-6 })
    }
}
