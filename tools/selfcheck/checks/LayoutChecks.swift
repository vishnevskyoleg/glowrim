import Foundation

@MainActor func layoutChecks() {
    Check.group("Раскладка")
    let m = ModelMetrics(hOut: 270, arm: 500, overlap: 149, corner: 560)
    let d = Fake.display("B", x: -1920, y: 40, 1920, 1080, scale: 1)
    let l = GarlandLayout.make(display: d, dock: DockInfo(), metrics: m, edges: .all, thickness: .medium)
    Check.equal("четыре края", l.strips.map(\.side), [.top, .right, .left, .bottom])
    Check.equal("четыре угла", l.corners.count, 4)
    Check.ok("окна внутри своего экрана", (l.strips.map(\.frame) + l.corners.map(\.frame)).allSatisfy { d.frame.contains($0) })
}
