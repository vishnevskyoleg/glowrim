import Foundation

@MainActor func displayChecks() {
    Check.group("Экраны")
    let a = Fake.display("A", 1728, 1117, main: true, safeTop: 32), b = Fake.display("B", x: -1920, y: 40, 1920, 1080, scale: 1)
    Check.equal("все", DisplaySelection.active([a, b], mode: .all, off: ["A"]).map(\.id), ["A", "B"])
    Check.equal("только главный", DisplaySelection.active([a, b], mode: .main, off: ["A"]).map(\.id), ["A"])
    Check.equal("выбранные", DisplaySelection.active([a, b], mode: .chosen, off: ["A", "нет такого"]).map(\.id), ["B"])
    Check.equal("надпись на экране с вырезом", DisplaySelection.signHost([b, a])?.id, "A")
}
