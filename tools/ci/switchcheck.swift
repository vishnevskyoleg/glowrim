import AppKit

// Выключатель гирлянды с настоящими окнами, внутри одного процесса с кодом приложения: важна яркость огней, а не только наличие окон.
// ТОЛЬКО на машине GitHub Actions: окна видны на экране. Запуск: tools/ci/displaycheck.sh
let env = ProcessInfo.processInfo.environment
guard env["GITHUB_ACTIONS"] == "true", env["RUNNER_ENVIRONMENT"] == "github-hosted" else { print("Отказ: только на машине GitHub Actions."); exit(64) }
setvbuf(stdout, nil, _IOLBF, 0)
var bad = 0
func check(_ name: String, _ ok: Bool, _ note: String) { print("  \(ok ? "ок  " : "СБОЙ")  \(name): \(note)"); if !ok { bad += 1 } }

@MainActor func run() {
    let settings = Settings()
    settings.enabled = true; settings.mode = .steady; settings.autoHideFullScreen = false; settings.hideOnCalls = false
    let garland = GarlandController(settings: settings)
    garland.rebuild()
    func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    /// Самая темная десятая часть огней и доля видимых окон.
    func state() -> (light: Double, windows: Int) {
        let l = garland.screens.flatMap { $0.units.map { Double($0.ember.opacity) } }.sorted()
        return (l.isEmpty ? 0 : l.prefix(max(1, l.count / 10)).reduce(0, +) / Double(max(1, l.count / 10)),
                garland.screens.flatMap(\.panels).filter { $0.isVisible && $0.alphaValue > 0.5 }.count)
    }
    func lit(_ name: String) { let s = state(); check(name, s.light > 0.5 && s.windows > 0, String(format: "яркость %.2f, окон %d", s.light, s.windows)) }
    func dark(_ name: String) { let s = state(); check(name, s.windows == 0, "окон \(s.windows)") }

    pump(4); lit("после запуска огни горят")
    for (name, offByWindow, onByWindow) in [("выключили в окне, включили клавишами", true, false), ("выключили и включили в окне", true, true),
                                            ("выключили клавишами, включили в окне", false, true), ("выключили и включили клавишами", false, false)] {
        GarlandController.viaSwitch = offByWindow
        settings.enabled = false
        pump(3); dark("\(name): спрятана")
        GarlandController.viaSwitch = onByWindow
        settings.enabled = true
        pump(4); lit("\(name): огни снова горят")
    }
    // не дождались конца гашения
    GarlandController.viaSwitch = true; settings.enabled = false; pump(0.7)
    GarlandController.viaSwitch = false; settings.enabled = true; pump(4); lit("включили посреди гашения: огни горят")
    for _ in 0..<6 { settings.enabled.toggle(); pump(0.08) }
    pump(4); lit("шесть быстрых нажатий: огни горят")
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.finishLaunching()
    run()
    print(bad == 0 ? "ИТОГ: ок" : "ИТОГ: сбоев \(bad)")
    exit(bad == 0 ? 0 : 1)
}
