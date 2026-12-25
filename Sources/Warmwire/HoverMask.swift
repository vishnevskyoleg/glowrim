import AppKit
import QuartzCore

/// Полупрозрачность только участка под указателем (~300 pt вдоль края): маска панели с мягкой «ямой».
final class HoverMask {
    let root: CALayer
    let alongX: Bool
    private let mask = CALayer()
    private let a = CALayer(), b = CALayer()
    private let hole = CAGradientLayer()
    private(set) var active = false
    static let width: CGFloat = 300

    init(root: CALayer, alongX: Bool) {
        self.root = root
        self.alongX = alongX
        mask.frame = root.bounds
        for l in [a, b] { l.backgroundColor = NSColor.white.cgColor; mask.addSublayer(l) }
        hole.startPoint = alongX ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0)
        hole.endPoint = alongX ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 1)
        hole.locations = [0, 0.3, 0.7, 1]
        hole.colors = Array(repeating: NSColor.white.cgColor, count: 4)
        mask.addSublayer(hole)
    }

    /// p — точка в координатах панели.
    func show(at p: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let W = HoverMask.width, sz = root.bounds.size
        if alongX {
            let x0 = min(max(p.x - W / 2, -W), sz.width)
            a.frame = CGRect(x: -10, y: 0, width: max(0, x0 + 10), height: sz.height)
            hole.frame = CGRect(x: x0, y: 0, width: W, height: sz.height)
            b.frame = CGRect(x: x0 + W, y: 0, width: max(0, sz.width - x0 - W + 10), height: sz.height)
        } else {
            let y0 = min(max(p.y - W / 2, -W), sz.height)
            a.frame = CGRect(x: 0, y: -10, width: sz.width, height: max(0, y0 + 10))
            hole.frame = CGRect(x: 0, y: y0, width: sz.width, height: W)
            b.frame = CGRect(x: 0, y: y0 + W, width: sz.width, height: max(0, sz.height - y0 - W + 10))
        }
        if !active {
            mask.frame = root.bounds
            root.mask = mask
        }
        CATransaction.commit()
        if !active {
            active = true
            let dim = NSColor(white: 1, alpha: 0.25).cgColor, full = NSColor.white.cgColor
            let to = [full, dim, dim, full]
            let anim = CABasicAnimation(keyPath: "colors")
            anim.fromValue = hole.presentation()?.colors ?? hole.colors
            anim.toValue = to
            anim.duration = 0.2
            hole.colors = to
            hole.add(anim, forKey: "fade")
        }
    }

    func hide() {
        guard active else { return }
        active = false
        let full = Array(repeating: NSColor.white.cgColor, count: 4)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, !self.active else { return }
            self.root.mask = nil
        }
        let anim = CABasicAnimation(keyPath: "colors")
        anim.fromValue = hole.presentation()?.colors ?? hole.colors
        anim.toValue = full
        anim.duration = 0.35
        hole.colors = full
        hole.add(anim, forKey: "fade")
        CATransaction.commit()
    }
}
