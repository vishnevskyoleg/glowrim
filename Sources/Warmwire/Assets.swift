import AppKit
import ImageIO

struct SpriteInfo: Decodable {
    let x: Double, y: Double          // центр диода (пучка) в px детали, y вниз
    let origin: [Int]                 // левый верхний угол спрайта в px детали
    let core: [Int], ember: [Int], lcore: [Int]   // прямоугольники в атласах (lcore — в отдельном, для светлой подложки)
    let coreOff: [Int]?, lcoreOff: [Int]?         // смещение ядра от левого верхнего угла тела, px детали
    let n: Int
    let family: Int
}

struct PieceInfo: Decodable {
    let name: String
    let kind: String                  // strip | end | corner
    let width: Int, height: Int
    let shadowPad: Int, glowPad: Int
    let synthOff: Bool
    let diodes: Int, families: Int
    let sprites: [SpriteInfo]
    let overlap: Int?
    let arm: Int?
}

struct ModelInfo: Decodable {
    let id: String
    let title: String
    let strips: [PieceInfo]
    let end: PieceInfo?
    let corner: PieceInfo?
}

struct AssetsFile: Decodable { let hOut: Int; let models: [ModelInfo] }

/// Загруженная деталь: изображения для contents слоев.
final class Piece {
    let info: PieceInfo
    let base: CGImage
    let glow: CGImage
    let shadowContact: CGImage
    let shadowWide: CGImage
    let cores: [CGImage], embers: [CGImage]
    private let dir: URL
    /// Ядра для светлой подложки — отдельный атлас, грузится только когда нужен.
    lazy var lightCores: [CGImage] = {
        let url = dir.appendingPathComponent("\(info.name)-lightsL.png")
        guard FileManager.default.fileExists(atPath: url.path) else { return cores }
        let atlas = Assets.native(Assets.loadPremultiplied(url))
        return info.sprites.map { atlas.cropping(to: CGRect(x: $0.lcore[0], y: $0.lcore[1], width: $0.lcore[2], height: $0.lcore[3]))! }
    }()

    /// Плотность хвои крупной сеткой (клетка 6 px): по ней видно, какие огни накрыты соседним участком.
    private static let cell = 6
    private lazy var cover: (w: Int, h: Int, a: [UInt8]) = {
        let w = max(1, info.width / Piece.cell), h = max(1, info.height / Piece.cell)
        var a = [UInt8](repeating: 0, count: w * h)
        a.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (w, h, a)
    }()

    /// Точка детали (доли ширины и высоты, y вниз) закрыта хвоей.
    func covers(_ u: CGFloat, _ v: CGFloat) -> Bool {
        guard u >= 0, u < 1, v >= 0, v < 1 else { return false }
        let c = cover
        return c.a[Int(v * CGFloat(c.h)) * c.w + Int(u * CGFloat(c.w))] > 150
    }

    init(info: PieceInfo, dir: URL) {
        self.info = info
        self.dir = dir
        base = Assets.load(dir.appendingPathComponent("\(info.name)-base.png"))
        glow = Assets.loadPremultiplied(dir.appendingPathComponent("\(info.name)-glow.png"))
        let sh = Assets.load(dir.appendingPathComponent("\(info.name)-shadow.png"))
        shadowContact = Assets.alphaFromChannel(sh, channel: 0)
        shadowWide = Assets.alphaFromChannel(sh, channel: 1)
        let atlas = Assets.native(Assets.loadPremultiplied(dir.appendingPathComponent("\(info.name)-lights.png")))
        func crop(_ r: [Int]) -> CGImage { atlas.cropping(to: CGRect(x: r[0], y: r[1], width: r[2], height: r[3]))! }
        cores = info.sprites.map { crop($0.core) }
        embers = info.sprites.map { crop($0.ember) }
    }
}

final class ModelPieces {
    let strips: [Piece]
    let end: Piece?
    let corner: Piece?
    let hOut: CGFloat
    /// Размеры для раскладки (Layout.swift).
    var metrics: ModelMetrics {
        ModelMetrics(hOut: hOut, arm: CGFloat(corner?.info.arm ?? 0), overlap: CGFloat(strips.first?.info.overlap ?? 120),
                     corner: corner.map { CGFloat($0.info.width) },
                     strips: strips.map { CGFloat($0.info.width) }, end: CGFloat(end?.info.width ?? 0))
    }
    init(strips: [Piece], end: Piece?, corner: Piece?, hOut: CGFloat) {
        self.strips = strips; self.end = end; self.corner = corner; self.hOut = hOut
    }
}

/// Надпись под вырезом камеры: база (с запеченной тенью и отсветом) и слой света.
final class SignArt {
    let base: CGImage
    let light: CGImage
    let width: CGFloat, height: CGFloat, pad: CGFloat, signWidth: CGFloat

    init?(name: String) {
        guard let dir = Bundle.main.resourceURL,
              let data = try? Data(contentsOf: dir.appendingPathComponent("sign.json")),
              let meta = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Double]],
              let m = meta[name] else { return nil }
        base = Assets.load(dir.appendingPathComponent("sign-\(name)-base.png"))
        light = Assets.loadPremultiplied(dir.appendingPathComponent("sign-\(name)-light.png"))
        width = CGFloat(m["width"] ?? 0); height = CGFloat(m["height"] ?? 0)
        pad = CGFloat(m["pad"] ?? 0); signWidth = CGFloat(m["signWidth"] ?? 1)
    }
}

final class Assets {
    let models: [ModelInfo]
    let hOut: Int
    private var cache: [String: ModelPieces] = [:]
    private let dir: URL

    init() {
        dir = Bundle.main.resourceURL!
        let data = try! Data(contentsOf: dir.appendingPathComponent("assets.json"))
        let file = try! JSONDecoder().decode(AssetsFile.self, from: data)
        models = file.models
        hOut = file.hOut
    }

    func pieces(for model: String) -> ModelPieces {
        let m = models.first { $0.id == model } ?? models[0]
        if let c = cache[m.id] { return c }
        cache.removeAll()          // держим в памяти только одну модель: остальные грузятся заново при выборе
        let p = ModelPieces(strips: m.strips.map { Piece(info: $0, dir: dir) },
                            end: m.end.map { Piece(info: $0, dir: dir) },
                            corner: m.corner.map { Piece(info: $0, dir: dir) },
                            hOut: CGFloat(hOut))
        cache[m.id] = p
        return p
    }

    static func load(_ url: URL) -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: true] as CFDictionary) else {
            fatalError("Не найден ресурс \(url.lastPathComponent)")
        }
        return img
    }

    /// Родной для Core Animation формат (BGRA, премультиплицированный): картинка в слое без копии в памяти процесса.
    static let nativeBitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    /// Перекладывает картинку в родной формат Core Animation (одна копия вместо двух: CG + CA).
    static func native(_ img: CGImage) -> CGImage {
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: NSScreen.main?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: nativeBitmapInfo) else { return img }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? img
    }

    /// PNG хранит уже премультиплицированные значения — помечаем байты как premultipliedLast,
    /// чтобы rgb не умножился на альфу второй раз.
    static func loadPremultiplied(_ url: URL) -> CGImage {
        let img = load(url)
        guard img.bitsPerComponent == 8, img.bitsPerPixel == 32,
              let data = img.dataProvider?.data, let provider = CGDataProvider(data: data) else { return img }
        return CGImage(width: img.width, height: img.height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: img.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? img
    }

    /// Черное изображение (премультиплицированное), альфа = выбранный канал исходника (для теней).
    static func alphaFromChannel(_ img: CGImage, channel: Int) -> CGImage {
        let w = img.width, h = img.height
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))   // PNG непрозрачный: каналы как данные
        let src = ctx.data!.assumingMemoryBound(to: UInt8.self)
        var out = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) { out[i * 4 + 3] = src[i * 4 + channel] }
        let provider = CGDataProvider(data: Data(out) as CFData)!
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
