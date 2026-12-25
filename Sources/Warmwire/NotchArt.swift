import AppKit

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
