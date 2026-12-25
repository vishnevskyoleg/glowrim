import CoreGraphics
import Foundation

// Проверка самих правил panelrules.swift: верный набор окон проходит, каждый вид ошибки ловится.
var bad = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "  ок   " : "  СБОЙ ", name); if !ok { bad += 1 } }

/// Восемь окон, как у ScreenGarland: четыре полосы и четыре угла.
func panels(_ m: Monitor, up: CGFloat = 0) -> [CGRect] {
    let f = m.frame, t = m.visible.minY, d: CGFloat = 100, c: CGFloat = 200, h = f.maxY - t
    return [CGRect(x: f.minX, y: t - up, width: f.width, height: d), CGRect(x: f.minX, y: t, width: d, height: h),
            CGRect(x: f.maxX - d, y: t, width: d, height: h), CGRect(x: f.minX, y: f.maxY - d, width: f.width, height: d),
            CGRect(x: f.minX, y: t - up, width: c, height: c), CGRect(x: f.maxX - c, y: t - up, width: c, height: c),
            CGRect(x: f.minX, y: f.maxY - c, width: c, height: c), CGRect(x: f.maxX - c, y: f.maxY - c, width: c, height: c)]
}
func monitor(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, dock: CGFloat = 0) -> Monitor {
    Monitor(id: id, frame: CGRect(x: x, y: y, width: w, height: h), visible: CGRect(x: x, y: y + 25, width: w, height: h - 25 - dock))
}
let main = monitor(1, 0, 0, 1920, 1080, dock: 70)
let others: [(String, Monitor)] = [("справа", monitor(2, 1920, 0, 2560, 1440)), ("слева", monitor(2, -1920, 200, 1920, 1080)),
                                   ("сверху", monitor(2, 0, -1440, 2560, 1440)), ("снизу", monitor(2, 300, 1080, 1280, 800)),
                                   ("вертикальный", monitor(2, 1920, -400, 1080, 1920))]
for (name, m) in others {
    let all = panels(main) + panels(m), ms = [main, m]
    func p(_ w: [CGRect], _ lit: Set<UInt32> = [1, 2]) -> [String] { PanelRules.problems(panels: w, monitors: ms, lit: lit) }
    check("\(name): верный набор", p(all).isEmpty)
    check("\(name): верх уехал под строку меню", p(panels(main, up: 60) + panels(m, up: 60)).isEmpty)
    check("\(name): дубль пойман", !p(all + [panels(m)[3]]).isEmpty)
    check("\(name): экран без гирлянды пойман", !p(panels(main)).isEmpty)
    check("\(name): лишняя гирлянда поймана", !p(all, [1]).isEmpty)
    check("\(name): выключенный экран без окон", p(panels(main), [1]).isEmpty)
    check("\(name): окна на прежнем месте после переезда пойманы", !p(panels(main) + panels(m).map { $0.offsetBy(dx: 37, dy: 53) }).isEmpty)
    for i in 0..<4 { var w = all; w.remove(at: 8 + i); check("\(name): пропавшая полоса \(i + 1) поймана", !p(w).isEmpty) }
}
let noBottom = panels(main).enumerated().filter { $0.offset != 3 }.map(\.element)
check("Dock почти во всю ширину: без нижней полосы верно", PanelRules.problems(panels: noBottom, monitors: [main], lit: [1], dockLength: 1700).isEmpty)
check("короткий Dock: пропавшая нижняя полоса поймана", !PanelRules.problems(panels: noBottom, monitors: [main], lit: [1], dockLength: 700).isEmpty)
check("длина Dock неизвестна: пропавшая нижняя полоса поймана", !PanelRules.problems(panels: noBottom, monitors: [main], lit: [1]).isEmpty)
check("окна отключенного экрана пойманы", !PanelRules.problems(panels: panels(main) + panels(others[0].1), monitors: [main], lit: [1]).isEmpty)
print(bad == 0 ? "ИТОГ: ок" : "ИТОГ: сбоев \(bad)")
exit(bad == 0 ? 0 : 1)
