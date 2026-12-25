import AppKit

// Быстрые проверки логики без окон: tools/selfcheck/fast.sh
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let window = UserDefaults.standard.bool(forKey: "window")
    let only = UserDefaults.standard.string(forKey: "only")      // одна часть: fastcheck -only надежность
    setvbuf(stdout, nil, _IOLBF, 0)      // если проверка упадет, все напечатанное до нее останется
    if !window && only == nil { supportChecks() }
    let parts: [(String, () -> Void)] = window ? [("окно настроек", { windowChecks() })] : [("мониторы", { displayChecks() }), ("раскладка", { layoutChecks() }), ("видимость", { visibilityChecks() }),
                                         ("свет", { lightChecks() }), ("скорость", { perfChecks() }), ("настройки", { settingsChecks() }),
                                         ("установка", { installChecks() }), ("надежность", { reliabilityChecks() }), ("события", { soakChecks() })]
    for (name, run) in parts where only == nil || only == name {
        let passed = Check.passed, failed = Check.failed, start = Date()
        run()
        let ok = Check.passed - passed, bad = Check.failed - failed, took = Date().timeIntervalSince(start)
        // пустая часть видна в отчете, иначе ее легко принять за проверенную
        if ok + bad == 0 { print("  пусто: \(name)") }
        else { print(String(format: "  \(bad == 0 ? "ок  " : "СБОЙ")  \(name): прошло \(ok), сбоев \(bad), %.1f с", took)) }
    }
    print("\nПройдено \(Check.passed), сбоев \(Check.failed)")
    exit(Check.failed == 0 ? 0 : 1)
}
