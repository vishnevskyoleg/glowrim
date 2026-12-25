import Foundation

/// Где открыть окно приложения. Числа вместо NSScreen: проверяется на искусственных экранах.
enum WindowPlacement {
    /// Просвет между окном и краем видимой области.
    static let margin: CGFloat = 8

    /// Экран с точкой. Указатель на верхней кромке имеет y = maxY, поэтому верхняя граница входит в экран, а нижняя нет
    /// (как у NSMouseInRect): у экрана, стоящего выше, это уже его нижний край.
    static func index(of p: CGPoint, in frames: [CGRect]) -> Int? {
        frames.firstIndex { p.x >= $0.minX && p.x < $0.maxX && p.y > $0.minY && p.y <= $0.maxY }
    }

    /// Рамка окна на экране с видимой областью visible.
    /// previous: где окно стояло раньше. На том же экране оно остается на месте, на другом открывается по центру.
    static func frame(ideal: CGSize, visible: CGRect, previous: CGRect? = nil) -> CGRect {
        let area = visible.insetBy(dx: margin, dy: margin)
        let size = CGSize(width: ideal.width, height: min(ideal.height, area.height))
        var origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        if let p = previous, visible.contains(CGPoint(x: p.midX, y: p.midY)) {
            origin = CGPoint(x: p.minX, y: p.maxY - size.height)      // держим верхний край: по нему окно двигают
        }
        // не помещается по ширине: виден левый край с кнопками окна
        origin.x = max(min(origin.x, area.maxX - size.width), area.minX)
        origin.y = max(min(origin.y, area.maxY - size.height), area.minY)
        return CGRect(x: origin.x.rounded(), y: origin.y.rounded(), width: size.width, height: size.height)
    }
}
