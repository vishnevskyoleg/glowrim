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

/// Папка с картинками программы. Адрес каждый раз берется заново: работающую программу могли перенести или заменить новой версией.
final class ResourceFolder {
    private let start: URL
    private let handle: Int32      // открытая папка: macOS по ней говорит, куда папку перенесли
    init(_ u: URL) {
        start = u
        handle = open(u.path, O_EVTONLY | O_CLOEXEC)
    }
    deinit { if handle >= 0 { close(handle) } }

    var url: URL {
        if FileManager.default.fileExists(atPath: start.path) { return start }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard handle >= 0, fcntl(handle, F_GETPATH, &path) == 0 else { return start }
        let now = String(cString: path)
        return FileManager.default.fileExists(atPath: now) ? URL(fileURLWithPath: now, isDirectory: true) : start
    }
}

/// Деталь гирлянды. Огни лежат в одном атласе на деталь и живут, пока гирлянда на экране. Ветки, тени и отсвет
/// нужны только для запекания: читаются при первом обращении и отпускаются после сборки.
final class Piece {
    let info: PieceInfo
    private var dir: URL { Assets.folder.url }
    private struct Sources { let base, glow, shadowContact, shadowWide: CGImage }
    private var sources: Sources?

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

    init(info: PieceInfo) { self.info = info }

    var base: CGImage { loaded().base }
    var glow: CGImage { loaded().glow }
    var shadowContact: CGImage { loaded().shadowContact }
    var shadowWide: CGImage { loaded().shadowWide }
    var hasSources: Bool { sources != nil }

    /// Ядра и тела огней.
    private(set) lazy var lights = atlas("lights")
    /// Ядра для светлой подложки — отдельный атлас, грузится только когда нужен.
    private(set) lazy var lightCores = atlas("lightsL")

    private func atlas(_ kind: String) -> CGImage {
        Assets.native(Assets.loadPremultiplied(dir.appendingPathComponent("\(info.name)-\(kind).png")))
    }

    @discardableResult private func loaded() -> Sources {
        if let s = sources { return s }
        let sh = Assets.load(dir.appendingPathComponent("\(info.name)-shadow.png"))
        let s = Sources(base: Assets.load(dir.appendingPathComponent("\(info.name)-base.png")),
                        glow: Assets.loadPremultiplied(dir.appendingPathComponent("\(info.name)-glow.png")),
                        shadowContact: Assets.alphaFromChannel(sh, channel: 0), shadowWide: Assets.alphaFromChannel(sh, channel: 1))
        sources = s
        return s
    }

    func loadSources() { loaded() }
    func releaseSources() { sources = nil }
    func loadLights(lightBackdrop: Bool) { _ = lights; if lightBackdrop { _ = lightCores } }

    /// Прямоугольник атласа в долях, для contentsRect.
    static func unit(_ r: [Int], in img: CGImage) -> CGRect {
        let w = CGFloat(img.width), h = CGFloat(img.height)
        return CGRect(x: CGFloat(r[0]) / w, y: CGFloat(r[1]) / h, width: CGFloat(r[2]) / w, height: CGFloat(r[3]) / h)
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
    var all: [Piece] { strips + [end, corner].compactMap { $0 } }
    /// Картинки модели на месте. Нет их, если программу удалили или новая версия еще копируется поверх работающей.
    var filesExist: Bool {
        let dir = Assets.folder.url
        return all.allSatisfy { p in
            ["base", "glow", "shadow", "lights", "lightsL"].allSatisfy {
                FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(p.info.name)-\($0).png").path)
            }
        }
    }

    /// Детали читаются с диска на нескольких ядрах: у каждой свои файлы, общих данных нет.
    func loadLights(lightBackdrop: Bool) { each { $0.loadLights(lightBackdrop: lightBackdrop) } }
    func loadSources() {
        let need = all.filter { !$0.hasSources }
        if !need.isEmpty { DispatchQueue.concurrentPerform(iterations: need.count) { need[$0].loadSources() } }
    }
    func releaseSources() { all.forEach { $0.releaseSources() } }
    private func each(_ work: (Piece) -> Void) {
        let list = all
        DispatchQueue.concurrentPerform(iterations: list.count) { work(list[$0]) }
    }
}

/// Надпись под вырезом камеры: база (с запеченной тенью и отсветом) и слой света.
final class SignArt {
    let base: CGImage
    let light: CGImage
    let width: CGFloat, height: CGFloat, pad: CGFloat, signWidth: CGFloat

    init?(name: String) {
        let dir = Assets.folder.url
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("sign.json")),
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
    static var folder = ResourceFolder(Bundle.main.resourceURL!)
    static func file(_ name: String) -> URL? {
        let u = folder.url.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    init() {
        let data = try! Data(contentsOf: Assets.folder.url.appendingPathComponent("assets.json"))
        let file = try! JSONDecoder().decode(AssetsFile.self, from: data)
        models = file.models
        hOut = file.hOut
    }

    func pieces(for model: String) -> ModelPieces {
        let m = models.first { $0.id == model } ?? models[0]
        if let c = cache[m.id] { releaseLater(c); return c }
        cache.removeAll()          // держим в памяти только одну модель: остальные грузятся заново при выборе
        let p = ModelPieces(strips: m.strips.map { Piece(info: $0) },
                            end: m.end.map { Piece(info: $0) },
                            corner: m.corner.map { Piece(info: $0) },
                            hOut: CGFloat(hOut))
        cache[m.id] = p
        releaseLater(p)
        return p
    }

    /// Гирлянды всех экранов собираются за один проход главного цикла. После него картинки для запекания не нужны.
    private func releaseLater(_ p: ModelPieces) { DispatchQueue.main.async { p.releaseSources() } }

    static func load(_ url: URL) -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: true] as CFDictionary) else {
            fatalError("Не найден ресурс \(url.lastPathComponent)")
        }
        return img
    }

    /// Родной для Core Animation формат (BGRA, премультиплицированный): картинка в слое без копии в памяти процесса.
    static let nativeBitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    /// Цветовое пространство главного экрана: при совпадении с экраном Core Animation не делает вторую копию.
    static var mainColorSpace: CGColorSpace { NSScreen.screens.first?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)! }

    /// Перекладывает картинку в родной формат Core Animation (одна копия вместо двух: CG + CA).
    static func native(_ img: CGImage) -> CGImage {
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: mainColorSpace,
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
