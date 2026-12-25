import CoreGraphics
import CryptoKit
import Foundation

/// Готовые картинки одного окна гирлянды: ветки с тенями и отсвет.
final class BakedPanel {
    /// Кусок веток. rect — место в окне, area — что лежит в картинке (на 2 px шире): доли окна, ось y вверх, как у слоя.
    struct Part {
        let image: CGImage
        let rect: CGRect
        let area: CGRect

        /// Рамка слоя и contentsRect. Стык частей ставится на целый пиксель экрана, поэтому его не видно.
        func place(in size: CGSize, scale: CGFloat) -> (frame: CGRect, crop: CGRect) {
            func snap(_ v: CGFloat, _ full: CGFloat) -> CGFloat { v <= 0 ? 0 : v >= 1 ? full : (v * full * scale).rounded() / scale }
            let x0 = snap(rect.minX, size.width), x1 = snap(rect.maxX, size.width)
            let y0 = snap(rect.minY, size.height), y1 = snap(rect.maxY, size.height)
            let f = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            return (f, CGRect(x: (x0 / size.width - area.minX) / area.width, y: (y0 / size.height - area.minY) / area.height,
                              width: f.width / size.width / area.width, height: f.height / size.height / area.height))
        }
    }
    let body: [Part]
    let glow: CGImage?
    init(body: [Part], glow: CGImage?) { self.body = body; self.glow = glow }

    /// Куски отсвета вдоль края. Каждый вырезается один раз: новый CGImage на каждом экране хранился бы отдельной копией.
    private var glowParts: [String: CGImage] = [:]
    func glowPart(_ r: CGRect) -> CGImage? {
        let key = "\(r)"
        if let i = glowParts[key] { return i }
        let i = glow?.cropping(to: r)
        glowParts[key] = i
        return i
    }

    static let whole = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// Угловое окно квадратное, а ветки в нем лежат буквой «Г»: пустой квадрат внутри занимает больше трети картинки.
    /// Делит ее на две части без этого квадрата. Точки не меняются.
    static func split(_ img: CGImage) -> [Part] {
        let all = [Part(image: img, rect: whole, area: whole)]
        let w = img.width, h = img.height, side = min(w, h)
        guard img.bitsPerPixel == 32, side > 8, let data = img.dataProvider?.data, let p = CFDataGetBytePtr(data) else { return all }
        let row = img.bytesPerRow
        // альфа — четвертый байт (Assets.nativeBitmapInfo); квадрат отсчитывается от угла (right, bottom), строки картинки идут сверху
        func empty(_ q: Int, _ right: Bool, _ bottom: Bool) -> Bool {
            let x0 = right ? w - q : 0, y0 = bottom ? h - q : 0
            for y in y0..<(y0 + q) { for x in x0..<(x0 + q) where p[y * row + x * 4 + 3] != 0 { return false } }
            return true
        }
        for (right, bottom) in [(true, true), (true, false), (false, true), (false, false)] where empty(side / 4, right, bottom) {
            var lo = side / 4, hi = side
            while hi - lo > 1 { let m = (lo + hi) / 2; if empty(m, right, bottom) { lo = m } else { hi = m } }
            let band = CGRect(x: 0, y: bottom ? 0 : lo, width: w, height: h - lo)
            let stub = CGRect(x: right ? 0 : lo, y: bottom ? h - lo : 0, width: w - lo, height: lo)
            let parts = [band, stub].compactMap { r -> Part? in
                // запас 2 px от соседней части: на стыке точки смешиваются так же, как в целой картинке
                let a = r.insetBy(dx: -2, dy: -2).intersection(CGRect(x: 0, y: 0, width: w, height: h))
                guard let i = copy(img, a) else { return nil }
                func unit(_ q: CGRect) -> CGRect {
                    CGRect(x: q.minX / CGFloat(w), y: 1 - q.maxY / CGFloat(h), width: q.width / CGFloat(w), height: q.height / CGFloat(h))
                }
                return Part(image: i, rect: unit(r), area: unit(a))
            }
            return parts.count == 2 ? parts : all
        }
        return all
    }

    /// Копия участка в своей памяти: обычный cropping держал бы всю картинку.
    private static func copy(_ img: CGImage, _ r: CGRect) -> CGImage? {
        guard let part = img.cropping(to: r), let cs = img.colorSpace,
              let ctx = CGContext(data: nil, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: Assets.nativeBitmapInfo) else { return nil }
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        return ctx.makeImage()
    }
}

/// Один набор картинок на все экраны одного размера, масштаба и цветового профиля.
/// Ссылки слабые: картинки живут, пока их держит хотя бы одна гирлянда, поэтому и повторная сборка с тем же видом
/// (сменился только Dock или подключили такой же монитор) берет готовое.
enum BakeCache {
    private final class Box { weak var value: BakedPanel?; init(_ v: BakedPanel) { value = v } }
    private static var items: [String: Box] = [:]

    static func find(_ key: String) -> BakedPanel? { items[key]?.value }
    static func store(_ key: String, _ v: BakedPanel) {
        items = items.filter { $0.value.value != nil }
        items[key] = Box(v)
    }
    static var liveCount: Int { items.values.filter { $0.value != nil }.count }

    /// Отпечаток цветового профиля: у двух мониторов одной модели профили могут отличаться.
    static func tag(_ cs: CGColorSpace?) -> String {
        guard let cs else { return "srgb" }
        if let d = cs.copyICCData() as Data? { return SHA256.hash(data: d).prefix(8).map { String(format: "%02x", $0) }.joined() }
        return (cs.name as String?) ?? "\(cs)"
    }
}
