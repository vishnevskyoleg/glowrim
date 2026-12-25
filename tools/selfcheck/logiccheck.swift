import AppKit
import SwiftUI

// Логика без экрана: полный экран на числах, теги обновлений, папка запуска, пауза огней, сон экрана, закрытие приветствия,
// заголовки запроса обновлений (адрес локального сервера — первый аргумент). Окна не показываются.
var bad = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "  ок   " : "  СБОЙ ", name); if !ok { bad += 1 } }

func fullScreenTests() {
    typealias W = FullScreen.Window
    let notch = FullScreen.Screen(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), safeTop: 32)
    let plain = FullScreen.Screen(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
    let second = FullScreen.Screen(frame: CGRect(x: 1728, y: 37, width: 1920, height: 1080))
    let app: pid_t = 10, other: pid_t = 11, own: pid_t = 99
    func win(_ pid: pid_t, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> W { W(pid: pid, frame: CGRect(x: x, y: y, width: w, height: h)) }
    func bar(_ s: FullScreen.Screen, _ h: CGFloat) -> W { W(pid: 1, frame: CGRect(x: s.frame.minX, y: s.frame.maxY - h, width: s.frame.width, height: h), isMenuBar: true) }
    func run(_ s: [FullScreen.Screen], _ w: [W], front: pid_t? = 10) -> Set<Int> { FullScreen.covered(screens: s, windows: w, frontPID: front, ownPID: own) }
    let full = win(app, 0, 0, 1728, 1085)
    check("вырез: окно 1085 из 1117, строки меню нет", run([notch], [full]) == [0])
    check("вырез: окно во все 1117", run([notch], [win(app, 0, 0, 1728, 1117)]) == [0])
    check("вырез: развернутое 1084 при скрытом Dock, строка меню есть", run([notch], [win(app, 0, 0, 1728, 1084), bar(notch, 33)]).isEmpty)
    check("вырез: окно 1085 вместе со строкой меню, обычный стол", run([notch], [full, bar(notch, 33)]).isEmpty)
    check("вырез: развернутое над Dock", run([notch], [win(app, 0, 71, 1728, 1013), bar(notch, 33)]).isEmpty)
    check("вырез: окон нет", run([notch], [bar(notch, 33)], front: nil).isEmpty)
    check("без выреза: окно 1080", run([plain], [win(app, 0, 0, 1920, 1080)]) == [0])
    check("без выреза: окно 1080, строка меню выехала под указателем", run([plain], [win(app, 0, 0, 1920, 1080), bar(plain, 24)]) == [0])
    check("без выреза: развернутое 1056 при скрытом Dock", run([plain], [win(app, 0, 0, 1920, 1056), bar(plain, 24)]).isEmpty)
    let l = win(app, 0, 0, 859, 1085), r = win(other, 869, 0, 859, 1085)
    check("Split View: две половины с разделителем", run([notch], [l, r]) == [0])
    check("Split View: доли 70 и 30", run([notch], [win(app, 0, 0, 1200, 1085), win(other, 1210, 0, 518, 1085)]) == [0])
    check("Split View: монитор без выреза", run([plain], [win(app, 0, 0, 955, 1080), win(other, 965, 0, 955, 1080)]) == [0])
    check("половина экрана без соседа", run([notch], [l]).isEmpty)
    check("две половины на обычном столе", run([notch], [l, r, bar(notch, 33)]).isEmpty)
    let film = win(other, 1728, 37, 1920, 1080), mail = win(app, 100, 100, 900, 700)
    check("второй монитор: фильм там, активна почта на первом", run([notch, second], [mail, bar(notch, 33), film]) == [1])
    check("второй монитор: фильм там, активен сам Glowrim", run([notch, second], [bar(notch, 33), film], front: own) == [1])
    check("второй монитор: полный экран на первом", run([notch, second], [full, bar(second, 24), win(other, 1800, 200, 900, 700)]) == [0])
    let left = FullScreen.Screen(frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080))
    check("второй монитор слева, x отрицательный", run([notch, left], [win(other, -1920, 0, 1920, 1080), mail, bar(notch, 33)]) == [1])
    check("оба экрана заняты", run([notch, second], [full, film]) == [0, 1])
    check("свое окно не считается", run([notch], [win(own, 0, 0, 1728, 1117)], front: own).isEmpty)
    // разбор системного списка: ось y вниз, прозрачные окна и чужие слои отбрасываются
    func raw(_ pid: Int32, _ layer: Int, _ n: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ a: Double = 1) -> [String: Any] {
        [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer, kCGWindowOwnerName as String: n, kCGWindowAlpha as String: a,
         kCGWindowBounds as String: ["X": x, "Y": y, "Width": w, "Height": h]]
    }
    let ws = FullScreen.windows(from: [raw(1, 24, "Window Server", 0, 0, 1728, 33), raw(10, 0, "Safari", 0, 32, 1728, 1085),
                                       raw(12, 0, "X", 0, 0, 9, 9, 0), raw(13, 25, "Y", 0, 0, 9, 9)], mainHeight: 1117)
    check("список окон: строка меню и окно, лишнее отброшено", ws.count == 2 && ws[0].isMenuBar && ws[1].frame == full.frame)
    // настоящий список этого Mac: строка меню находится тем же способом
    let live = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let got = FullScreen.windows(from: live, mainHeight: NSScreen.screens.first?.frame.height ?? 0)
    print("  сейчас на этом Mac: окон \(got.count), строка меню \(got.contains { $0.isMenuBar } ? "есть" : "нет")")
}

@MainActor func appTests() {
    for (a, b, want) in [("1.0.2", "1.0.1", true), ("1.0.1", "1.0", true), ("1.1", "1.0.9", true), ("1.0.1", "1.0.1", false), ("1.0", "1.0.1", false),
                         ("1.0.2-rc1", "1.0.1", false), ("2.0-beta", "1.0.1", false), ("", "1.0.1", false)] {
        check("тег «\(a)» против \(b): \(want ? "новее" : "не новее")", Links.Handler.isNewer(a, than: b) == want)
    }
    check("запуск при входе: из «Программ» можно", !LoginItem.isTemporary(path: "/Applications/Glowrim.app"))
    check("запуск при входе: из образа нельзя", LoginItem.isTemporary(path: "/Volumes/Glowrim/Glowrim.app"))
    check("запуск при входе: из временной копии нельзя", LoginItem.isTemporary(path: "/private/var/folders/x/T/AppTranslocation/1/d/Glowrim.app"))

    let d = LightDriver.shared, key = NSObject()
    d.set(key: key, curves: [], tracks: [], fps: 15); check("огни: таймер идет", d.isTicking)
    d.paused = true; check("огни: пауза останавливает таймер", !d.isTicking)
    d.set(key: key, curves: [], tracks: [], fps: 10); check("огни: смена режима в паузе таймер не будит", !d.isTicking)
    d.paused = false; check("огни: после паузы таймер идет", d.isTicking)
    d.remove(key: key)

    // сон экрана: уведомления получает контроллер без единого окна гирлянды
    let app = Probe()
    let garland = GarlandController(settings: app.settings); app.garland = garland
    let wnc = NSWorkspace.shared.notificationCenter
    wnc.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
    check("сон экрана: огни стоят", garland.displaysAsleep && !d.isTicking)
    wnc.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
    check("сон экрана: смена приложения огни не будит", !d.isTicking)
    wnc.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
    check("пробуждение: флаг снят", !garland.displaysAsleep)

    // приветствие закрыто мимо «Готово»: окно создано, но не показано
    let w = app.makeWelcomeWindow()
    check("приветствие: окно не показано", !w.isVisible)
    // первая отрисовка SwiftUI занимает главный поток, поэтому ждем события, а не время (не дольше 6 с), затем проверяем, что повторов нет
    let t0 = Date(); w.close()
    while (app.dock < 1 || app.tips < 1) && Date().timeIntervalSince(t0) < 6 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    print(String(format: "  приветствие закрыто: обработано за %.2f с", Date().timeIntervalSince(t0)))
    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    check("приветствие: значок в Dock пересчитан", app.dock == 1)
    check("приветствие: подсказка про строку меню один раз", app.tips == 1)
    check("приветствие: ссылка на окно сброшена", app.welcomeWindow == nil)
    let other = NSWindow(); other.isReleasedWhenClosed = false; other.delegate = app
    other.close(); RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    check("закрытие настроек подсказку не вызывает", app.dock == 2 && app.tips == 1)

    if CommandLine.arguments.count > 1, let u = URL(string: CommandLine.arguments[1]) {
        var body = "", done = false
        let s = URLSession(configuration: .ephemeral)
        s.dataTask(with: Links.request(u)) { data, _, _ in
            let t = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            DispatchQueue.main.async { body = t; done = true }
        }.resume()
        let end = Date().addingTimeInterval(12)
        while !done && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        print("  запрос обновлений:", body.split(whereSeparator: \.isNewline).joined(separator: " | "))
        check("запрос: язык Mac не уходит, cookies нет", body.contains("Accept-Language: en\n") && !body.lowercased().contains("cookie"))
    }
}

final class Probe: AppDelegate {
    var dock = 0, tips = 0
    override func updateDockIcon() { dock += 1 }
    override func showMenuBarTip() { tips += 1 }
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    fullScreenTests(); appTests()
    print(bad == 0 ? "ИТОГ: ок" : "ИТОГ: сбоев \(bad)")
    exit(bad == 0 ? 0 : 1)
}
