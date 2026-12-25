// Prints lamp and glow brightness of the real Mac code (Blink.swift, LightDriver.swift) frame by frame.
// No windows, no screen. The clock is replaced, so minutes of light take a second. Built and run by mac.sh.
import Foundation
import QuartzCore

func L(_ s: String) -> String { s }
enum ScreenGarland { struct GlowBucket { let layer: CALayer; let members: [Int] } }

@main enum Main {
    static func main() {
        // out, then mode,speed,perimeter,fps,frames,lamps,ignite,speed after a third,go out after two thirds
        let a = CommandLine.arguments
        var out = Data()
        var clock = 1000.0
        let driver = LightDriver.shared
        driver.now = { clock }
        for spec in a.dropFirst(2) {
            let n = spec.split(separator: ",").map { Double($0)! }
            let P = n[2], fps = n[3], frames = Int(n[4]), count = Int(n[5])
            var r = SplitMix(seed: 42)
            var units: [LightUnit] = []
            for i in 0..<count {
                let s = (Double(i) + r.next()) / Double(count) * P - 10
                units.append(LightUnit(core: CALayer(), ember: CALayer(), s: s, family: 123456 + i / 5 * 37, j: r.next(),
                                       g: Float(0.88 + r.next() * 0.12), ch: i % 4))
            }
            var glows: [ScreenGarland.GlowBucket] = []
            for b in 0..<(count / 8) { glows.append(.init(layer: CALayer(), members: Array(b * 8..<b * 8 + 8))) }
            let key = NSObject(), other = NSObject()
            let mode = BlinkMode(rawValue: Int(n[0]))!
            clock = 1000
            // another mode first: the time of the tested one starts at 1000
            func apply(_ k: NSObject, _ m: BlinkMode, _ s: Double, _ ignite: Bool) {
                Blink.apply(key: k, mode: m, speed: Speed(rawValue: Int(s))!, units: k === key ? units : [], glows: k === key ? glows : [],
                            perimeter: P, eco: fps < 15, reduceMotion: false, ignite: ignite)
            }
            apply(other, mode == .steady ? .wave : .steady, 1, false)
            apply(key, mode, n[1], n[6] > 0)
            for f in 0..<frames {
                clock = 1000 + Double(f) / fps
                if f == frames / 3 && n[7] >= 0 { apply(key, mode, n[7], false) }
                if f == frames * 2 / 3 && n[8] > 0 { driver.fadeOut(key: key) }
                driver.tick()
                for v in units.map({ $0.ember.opacity }) + glows.map({ $0.layer.opacity }) { withUnsafeBytes(of: v) { out.append(contentsOf: $0) } }
            }
            driver.remove(key: key); driver.remove(key: other)
        }
        try! out.write(to: URL(fileURLWithPath: a[1]))
    }
}
