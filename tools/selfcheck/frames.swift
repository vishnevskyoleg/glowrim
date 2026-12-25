import AppKit
import ImageIO
import QuartzCore

// Кадры гирлянды в файл без окон на экране: искусственный экран нужного размера, панели строятся как в приложении
// (orderFront не вызывается), слои складываются в прозрачный PNG. Фон и замеры добавляет frames.py.
// Сборка и запуск: tools/selfcheck/frames.sh <папка> [фильтр имен]
final class FakeScreen: NSScreen {
    let f: NSRect, v: NSRect, sc: CGFloat, top: CGFloat, notch: CGFloat
    init(_ size: CGSize, scale: CGFloat, menu: CGFloat, safeTop: CGFloat = 0, notch: CGFloat = 0, dock: Int = -1, dockSize: CGFloat = 70) {
        f = NSRect(origin: .zero, size: size)
        var r = NSRect(x: 0, y: 0, width: size.width, height: size.height - menu)
        if dock == 0 { r.origin.y += dockSize; r.size.height -= dockSize }
        if dock == 1 { r.origin.x += dockSize; r.size.width -= dockSize }
        if dock == 2 { r.size.width -= dockSize }
        v = r; sc = scale; top = safeTop; self.notch = notch
        super.init()
    }
    override var frame: NSRect { f }
    override var visibleFrame: NSRect { v }
    override var backingScaleFactor: CGFloat { sc }
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets(top: top, left: 0, bottom: 0, right: 0) }
    override var colorSpace: NSColorSpace? { .sRGB }
    override func isEqual(_ o: Any?) -> Bool { (o as AnyObject?) === self }
    override var hash: Int { ObjectIdentifier(self).hashValue }
}

struct Config { let name: String; let screen: FakeScreen }

@MainActor func run() {
    let args = CommandLine.arguments
    let out = URL(fileURLWithPath: args[1])
    let filter = args.count > 2 ? args[2].split(separator: ",").map(String.init) : []
    let configs = [
        Config(name: "13in@2x", screen: FakeScreen(CGSize(width: 1470, height: 956), scale: 2, menu: 33, safeTop: 32, notch: 180, dock: 0)),
        Config(name: "16in@2x", screen: FakeScreen(CGSize(width: 1728, height: 1117), scale: 2, menu: 33, safeTop: 32, notch: 185, dock: 0)),
        Config(name: "24in@1x", screen: FakeScreen(CGSize(width: 1920, height: 1080), scale: 1, menu: 25)),
        Config(name: "27in@1x", screen: FakeScreen(CGSize(width: 2560, height: 1440), scale: 1, menu: 25, dock: 0)),
        Config(name: "27in@2x", screen: FakeScreen(CGSize(width: 2560, height: 1440), scale: 2, menu: 25)),
        Config(name: "32in@1x", screen: FakeScreen(CGSize(width: 3840, height: 2160), scale: 1, menu: 25)),
        Config(name: "32in@2x", screen: FakeScreen(CGSize(width: 3008, height: 1692), scale: 2, menu: 25, dock: 1)),
        Config(name: "vertical@1x", screen: FakeScreen(CGSize(width: 1080, height: 1920), scale: 1, menu: 25)),
        Config(name: "vertical@2x", screen: FakeScreen(CGSize(width: 1440, height: 2560), scale: 2, menu: 25, dock: 2)),
    ]
    let assets = Assets()
    let settings = Settings()
    let thick = args.count > 3 ? Int(args[3]) ?? 1 : 1
    settings.thickness = Thickness(rawValue: thick) ?? .medium
    settings.edges = .all
    for m in assets.models {
        let pieces = assets.pieces(for: m.id)
        for (i, c) in configs.enumerated() {
            for light in [false, true] {
                let name = "\(m.id)_\(c.name)_\(light ? "light" : "dark")"
                if !filter.isEmpty, !filter.allSatisfy({ name.contains($0) }) { continue }
                autoreleasepool {
                    let g = ScreenGarland(screen: c.screen, pieces: pieces, settings: settings, lightBackdrop: light, screenIndex: i % 3)
                    let s = c.screen.sc
                    let w = Int(c.screen.f.width * s), h = Int(c.screen.f.height * s)
                    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: Assets.nativeBitmapInfo)!
                    ctx.interpolationQuality = .high
                    ctx.scaleBy(x: s, y: s)
                    for p in g.panels {
                        ctx.saveGState()
                        ctx.translateBy(x: p.frame.minX, y: p.frame.minY)
                        ctx.clip(to: CGRect(origin: .zero, size: p.frame.size))
                        p.contentView!.layer!.render(in: ctx)
                        ctx.restoreGState()
                    }
                    let d = CGImageDestinationCreateWithURL(out.appendingPathComponent(name + ".png") as CFURL, "public.png" as CFString, 1, nil)!
                    CGImageDestinationAddImage(d, ctx.makeImage()!, nil)
                    CGImageDestinationFinalize(d)
                    let dock = DockInfo.read(screen: c.screen)
                    print("\(name) огней \(g.units.count) панелей \(g.panels.count) видимых \(g.panels.filter { $0.isVisible }.count) dock \(dock.side) \(Int(dock.length))")
                    g.close()
                }
            }
        }
    }
}
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    run()
}
