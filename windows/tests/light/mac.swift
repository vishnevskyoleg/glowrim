// Prints bulb and glow brightness of the real Mac code (Blink.swift) frame by frame. No windows, no screen.
// Built and run by mac.sh. The clock is replaced, so minutes of light take a second.
import Foundation
import QuartzCore

var clock = 1000.0
func CACurrentMediaTime() -> CFTimeInterval { clock }
func L(_ s: String) -> String { s }
enum ScreenGarland { struct GlowBucket { let layer: CALayer; let members: [Int] } }

@main enum Main {
    static func main() {
        // out, then mode speed perimeter fps frames bulbs ignite for every run
        let a = CommandLine.arguments
        var out = Data()
        for spec in a.dropFirst(2) {
            let n = spec.split(separator: ",").map { Double($0)! }
            let P = n[2], fps = n[3], count = Int(n[5])
            var r = SplitMix(seed: 42)
            var units: [LightUnit] = []
            for i in 0..<count {
                let s = (Double(i) + r.next()) / Double(count) * P - 10
                units.append(LightUnit(core: CALayer(), ember: CALayer(), s: s, family: 123456 + i / 5 * 37, j: r.next(),
                                       g: Float(0.88 + r.next() * 0.12), ch: i % 4))
            }
            var glows: [ScreenGarland.GlowBucket] = []
            for b in 0..<(count / 8) { glows.append(.init(layer: CALayer(), members: Array(b * 8..<b * 8 + 8))) }
            let key = NSObject()
            clock = 1000
            Blink.apply(key: key, mode: BlinkMode(rawValue: Int(n[0]))!, speed: Speed(rawValue: Int(n[1]))!, units: units, glows: glows,
                        perimeter: P, eco: fps < 15, reduceMotion: false, ignite: n[6] > 0)
            for f in 0..<Int(n[4]) {
                clock = 1000 + Double(f) / fps
                LightDriver.shared.tick()
                for v in units.map({ $0.ember.opacity }) + glows.map({ $0.layer.opacity }) { withUnsafeBytes(of: v) { out.append(contentsOf: $0) } }
            }
            LightDriver.shared.remove(key: key)
        }
        try! out.write(to: URL(fileURLWithPath: a[1]))
    }
}
