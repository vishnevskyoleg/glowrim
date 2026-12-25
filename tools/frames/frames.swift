import AppKit
import ImageIO
import QuartzCore

// Кадры гирлянды в файл без окон на экране: искусственный экран нужного размера, панели строятся как в приложении
// (orderFront не вызывается), слои складываются в прозрачный PNG. Фон и замеры добавляет frames.py.
// Сборка и запуск: tools/frames/frames.sh <папка> [фильтр имен]
struct Config {
    let name: String, display: DisplayInfo, dock: DockInfo
    /// side: сторона Dock (0 низ, 1 лево, 2 право, -1 нет), length: его длина.
    init(_ name: String, _ w: CGFloat, _ h: CGFloat, _ scale: CGFloat, notch: CGFloat = 0, side: Int = -1, length: CGFloat = 0) {
        let menu: CGFloat = notch > 0 ? 33 : 25, tile: CGFloat = 70
        var v = CGRect(x: 0, y: 0, width: w, height: h - menu)
        if side == 0 { v.origin.y += tile; v.size.height -= tile }
        if side == 1 { v.origin.x += tile; v.size.width -= tile }
        if side == 2 { v.size.width -= tile }
        self.name = name
        dock = DockInfo(side: side, length: length)
        display = DisplayInfo(id: name, name: name, frame: CGRect(x: 0, y: 0, width: w, height: h), visibleFrame: v, scale: scale,
                              safeTop: notch > 0 ? 32 : 0,
                              notchLeft: notch > 0 ? CGRect(x: 0, y: h - 32, width: (w - notch) / 2, height: 32) : nil,
                              notchRight: notch > 0 ? CGRect(x: (w + notch) / 2, y: h - 32, width: (w - notch) / 2, height: 32) : nil,
                              isMain: true, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }
}

@MainActor func run() {
    let args = CommandLine.arguments
    let out = URL(fileURLWithPath: args[1])
    let filter = args.count > 2 ? args[2].split(separator: ",").map(String.init) : []
    let configs = [
        Config("13in@2x", 1470, 956, 2, notch: 180, side: 0, length: 1235),
        Config("16in@2x", 1728, 1117, 2, notch: 185, side: 0, length: 1235),
        Config("24in@1x", 1920, 1080, 1),
        Config("27in@1x", 2560, 1440, 1, side: 0, length: 1235),
        Config("27in@2x", 2560, 1440, 2),
        Config("32in@1x", 3840, 2160, 1),
        Config("32in@2x", 3008, 1692, 2, side: 1, length: 1235),
        Config("vertical@1x", 1080, 1920, 1),
        Config("vertical@2x", 1440, 2560, 2, side: 2, length: 1235),
    ]
    let assets = Assets()
    let settings = Settings()
    let thick = args.count > 3 ? Int(args[3]) ?? 1 : 1
    settings.thickness = Thickness(rawValue: thick) ?? .medium
    settings.edges = .all
    settings.notchLights = args.contains("notch")
    settings.sign = .none
    for m in assets.models {
        let pieces = assets.pieces(for: m.id)
        for (i, c) in configs.enumerated() {
            for light in [false, true] {
                let name = "\(m.id)_\(c.name)_\(light ? "light" : "dark")"
                if !filter.isEmpty, !filter.allSatisfy({ name.contains($0) }) { continue }
                autoreleasepool {
                    let g = ScreenGarland(display: c.display, dock: c.dock, pieces: pieces, settings: settings,
                                          lightBackdrop: light, hostsSign: true, seed: i % 3)
                    let s = c.display.scale
                    let w = Int(c.display.frame.width * s), h = Int(c.display.frame.height * s)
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
                    print("\(name) огней \(g.units.count) панелей \(g.panels.count) видимых \(g.panels.filter { $0.isVisible }.count)")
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
