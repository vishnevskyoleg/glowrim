import Foundation

/// Общий счет проверок. Каждая часть кладет свои проверки в свой файл этой папки, функция уже вызывается из main.swift.
enum Check {
    static var failed = 0, passed = 0
    static func group(_ name: String) { print("\n\(name)") }
    static func ok(_ name: String, _ condition: Bool) {
        if condition { passed += 1 } else { failed += 1; print("  СБОЙ  \(name)") }
    }
    static func equal<T: Equatable>(_ name: String, _ got: T, _ want: T) {
        if got == want { passed += 1 } else { failed += 1; print("  СБОЙ  \(name): \(got), ожидалось \(want)") }
    }
}

/// Искусственные экраны. Строка меню 25 pt (с вырезом 32 pt), Dock нет.
enum Fake {
    static func display(_ id: String, x: CGFloat = 0, y: CGFloat = 0, _ w: CGFloat, _ h: CGFloat, scale: CGFloat = 2, main: Bool = false,
                        safeTop: CGFloat = 0, menu: CGFloat? = nil, dock: CGFloat = 0) -> DisplayInfo {
        let bar = menu ?? (safeTop > 0 ? safeTop : 25)
        return DisplayInfo(id: id, name: id, frame: CGRect(x: x, y: y, width: w, height: h),
                           visibleFrame: CGRect(x: x, y: y + dock, width: w, height: h - bar - dock),
                           scale: scale, safeTop: safeTop, isBuiltin: safeTop > 0, isMain: main)
    }
}

/// Ждет время и все, что уже поставлено в главную очередь: через нее приходят перемены настроек.
/// На загруженной машине одного времени мало: оно истекает раньше, чем очередь доходит до доставки.
@MainActor func waitDelivered(_ s: TimeInterval) {
    RunLoop.main.run(until: Date().addingTimeInterval(s))
    var done = false
    // таймером, а не сразу: просроченные дела со сроком раньше этого выполнятся до него
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.001) { done = true }
    let limit = Date().addingTimeInterval(20)
    while !done, Date() < limit { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    if !done { Check.ok("главная очередь ответила за 20 с", false) }
}

/// Искусственные экраны сами должны быть верными: на них держатся остальные проверки.
func supportChecks() {
    Check.ok("настройки проверок отдельно от установленного Glowrim", Bundle.main.bundleIdentifier?.hasPrefix("com.glowrim.selfcheck.") == true)
    Check.group("Искусственные экраны")
    let plain = Fake.display("A", x: -1920, y: 100, 1920, 1080, scale: 1, dock: 70)
    Check.equal("строка меню 25 pt сверху", plain.frame.maxY - plain.visibleFrame.maxY, 25)
    Check.equal("Dock 70 pt снизу", plain.visibleFrame.minY - plain.frame.minY, 70)
    Check.equal("начало экрана отрицательное", plain.visibleFrame.minX, -1920)
    let notch = Fake.display("B", 1728, 1117, main: true, safeTop: 32)
    Check.ok("вырез: встроенный главный экран", notch.isBuiltin && notch.isMain && notch.frame.maxY - notch.visibleFrame.maxY == 32)
}
