import AppKit

// Быстрые проверки логики без окон: tools/selfcheck/fast.sh
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    displayChecks()
    layoutChecks()
    visibilityChecks()
    lightChecks()
    perfChecks()
    settingsChecks()
    installChecks()
    print("\nПройдено \(Check.passed), сбоев \(Check.failed)")
    exit(Check.failed == 0 ? 0 : 1)
}
