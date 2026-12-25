import AppKit

// Живые проверки установки и обновлений без экрана (таблицы решений — в checks/InstallChecks.swift). Собирается с исходниками программы внутрь пустого приложения с отдельным Bundle ID.
//   net <адрес сервера>       настоящие запросы к локальному серверу
//   place <путь>              откуда открыта программа по этому пути
//   copy <журнал>             живая копия без окон: пишет в журнал, осталась она или уступила
//   settings write | read     настройки этой версии
var bad = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "  ок   " : "  СБОЙ ", name); if !ok { bad += 1 } }

func net(_ base: String) {
    func ask(_ url: String) -> (Updates.Answer?, Double) {
        var got: Updates.Answer?; let t = Date()
        Updates.fetch(URL(string: url)!) { got = $0 }
        while got == nil && Date().timeIntervalSince(t) < 25 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return (got, Date().timeIntervalSince(t))
    }
    if case .available(let v, _, _)? = ask(base + "new").0 { check("сервер: новая версия \(v)", v == "9.0") } else { check("сервер: новая версия", false) }
    check("сервер: та же версия", ask(base + "same").0 == .latest)
    check("сервер: ошибка 500", ask(base + "500").0 == .broken)
    check("сервер: страница вместо ответа", ask(base + "html").0 == .broken)
    if case .limited(let t?)? = ask(base + "limit").0 { check("сервер: лимит, время в будущем", t > Date()) } else { check("сервер: лимит", false) }
    check("сервер: оборванный ответ", ask(base + "cut").0 != .latest)
    let (slow, sec) = ask(base + "hang")
    check(String(format: "сервер: молчит, ответ окну через %.0f с", sec), slow == .broken && sec < 21)
    check("сервера нет", ask("http://127.0.0.1:1/").0 == .offline)
}

func line(_ s: Settings) -> String {
    "model=\(s.model) mode=\(s.mode.rawValue) thickness=\(s.thickness.rawValue) speed=\(s.speed.rawValue) brightness=\(s.brightness) edges=\(s.edges.rawValue)"
        + " enabled=\(s.enabled) full=\(s.autoHideFullScreen) calls=\(s.hideOnCalls) menu=\(s.menuBarIcon) dock=\(s.dockIcon) sign=\(s.sign.rawValue)"
        + " typing=\(s.calmWhileTyping) notch=\(s.notchLights) first=\(s.firstLaunchDone)"
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let a = CommandLine.arguments
    precondition(Bundle.main.bundleIdentifier?.hasPrefix("com.glowrim.installtest") == true, "проверка только со своим Bundle ID")
    switch a[1] {
    case "net": net(a[2])
    case "place": print(Place.of(bundle: URL(fileURLWithPath: a[2]))); exit(0)
    case "copy":
        func log(_ s: String) {
            // O_APPEND: обе копии пишут одновременно, при отдельных «в конец» и «записать» одна строка ложилась поверх другой
            let line = Array("\(AppName.version) \(ProcessInfo.processInfo.processIdentifier) \(s)\n".utf8), f = open(a[2], O_WRONLY | O_APPEND)
            precondition(f >= 0 && write(f, line, line.count) == line.count, "журнал не записан")
            close(f)
        }
        guard Copy.claim() else { log("уступила"); exit(0) }
        log("осталась")
        let quit = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in log("закрыта") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { exit(3) }
        withExtendedLifetime(quit) { NSApplication.shared.run() }
    case "settings":
        let s = Settings()
        if a[2] == "write" {
            s.model = "whitesnow"; s.mode = .chase; s.thickness = .lush; s.speed = .slow; s.brightness = 0.45; s.edges = .topSides
            s.enabled = false; s.autoHideFullScreen = false; s.hideOnCalls = false; s.menuBarIcon = false; s.dockIcon = true
            s.sign = .wire; s.calmWhileTyping = false; s.notchLights = true; s.firstLaunchDone = true
            UserDefaults.standard.synchronize()
        }
        print(line(Settings())); exit(0)
    default: print("net | place | copy | settings"); exit(2)
    }
    print(bad == 0 ? "ИТОГ: ок" : "ИТОГ: сбоев \(bad)")
    exit(bad == 0 ? 0 : 1)
}
