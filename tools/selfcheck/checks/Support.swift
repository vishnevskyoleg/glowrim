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
