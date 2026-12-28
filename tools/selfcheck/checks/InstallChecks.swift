import AppKit
import ServiceManagement

// Таблицы решений: место запуска, две копии, запуск при входе, ответ GitHub. Живые проверки: tools/selfcheck/install.sh
@MainActor func installChecks() {
    Check.group("Установка и обновления")
    placeRules(); copyRules(); loginRules(); updateRules(); languageRules()
}

/// Языки программы записаны в Info.plist: без них macOS считает программу английской, и системные пункты меню
/// «Окно» и роли для VoiceOver на русском Mac остаются английскими.
@MainActor private func languageRules() {
    let script = (try? String(contentsOfFile: "build.sh", encoding: .utf8)) ?? ""
    let body = script.components(separatedBy: "<<PLIST\n").last?.components(separatedBy: "\nPLIST\n").first ?? ""
    let plist = (try? PropertyListSerialization.propertyList(from: Data(body.utf8), format: nil)) as? [String: Any]
    Check.ok("Info.plist из build.sh читается", plist?["CFBundleIdentifier"] != nil)
    let languages = plist?["CFBundleLocalizations"] as? [String] ?? []
    Check.equal("Info.plist: языки программы", languages.sorted(), Language.allCases.map(\.rawValue).sorted())
    Check.equal("русский Mac: системные надписи русские", Bundle.preferredLocalizations(from: languages, forPreferences: ["ru-RU", "en-US"]).first, "ru")
    Check.equal("новая версия по-английски", Loc.en["Доступна версия"].map { $0 + " 1.2.0" }, "New version available: 1.2.0")
}

@MainActor private func placeRules() {
    let h = "/home/me"
    for (p, ro, want) in [("/Applications/Glowrim.app", false, Place.permanent), ("/home/me/Applications/Glowrim.app", false, .permanent),
                          ("/Volumes/Glowrim/Glowrim.app", true, .diskImage), ("/Volumes/Work SSD/Apps/Glowrim.app", false, .permanent),
                          ("/private/var/folders/x/T/AppTranslocation/1/d/Glowrim.app", true, .translocated),
                          ("/home/me/Downloads/Glowrim.app", false, .downloads), ("/home/me/Downloads Old/Glowrim.app", false, .permanent),
                          ("/home/me/.Trash/Glowrim.app", false, .trash)] {
        Check.ok("место: \(p) → \(want)", Place.of(path: p, readOnlyVolume: ro, home: h) == want)
    }
    Check.ok("запуск при входе: только с постоянного места",
          LoginItem.refusal(.permanent) == nil && [.diskImage, .translocated, .downloads, .trash].allSatisfy { LoginItem.refusal($0) != nil })
}

@MainActor private func copyRules() {
    func c(_ v: String, _ p: Place, _ t: Double, _ pid: pid_t = 1) -> Copy { Copy(pid: pid, version: v, place: p, started: t) }
    Check.ok("две копии: новая 1.1.0 сменяет работающую 1.0.1", c("1.1.0", .permanent, 9).beats(c("1.0.1", .permanent, 1)))
    Check.ok("две копии: новая из образа сменяет старую из «Программ»", c("1.1.0", .diskImage, 9).beats(c("1.0", .permanent, 1)))
    Check.ok("две копии: случайно открытая старая уступает", !c("1.0.1", .permanent, 9).beats(c("1.1.0", .permanent, 1)))
    Check.ok("две копии: «Программы» сменяют ту же версию из образа", c("1.1.0", .permanent, 9).beats(c("1.1.0", .diskImage, 1)))
    Check.ok("две копии: та же версия, работает первая", !c("1.1.0", .permanent, 9).beats(c("1.1.0", .permanent, 1)))
    var all: [Copy] = [], pid: pid_t = 1
    for v in ["1.0", "1.0.1", "1.1.0", ""] { for p in [Place.permanent, .diskImage, .translocated, .downloads] { for t in [1.0, 2.0] {
        all.append(c(v, p, t, pid)); pid += 1; all.append(c(v, p, t, pid)); pid += 1
    } } }
    var clash = 0
    for a in all { for b in all where a.pid != b.pid && a.beats(b) == b.beats(a) { clash += 1 } }
    Check.ok("две копии: в \(all.count * (all.count - 1) / 2) парах остается ровно одна", clash == 0)
}

@MainActor private func loginRules() {
    typealias S = LoginItem.Step
    let table: [(String, SMAppService.Status, Bool?, String?, Place, S)] = [
        ("включен, первый запуск 1.1.0 после 1.0.1", .enabled, nil, nil, .permanent, .remember(true)),
        ("обновление сбросило запись", .notFound, true, "1.1.0", .permanent, .registerAgain),
        ("обновление сбросило запись, другой ответ службы", .notRegistered, true, "1.1.0", .permanent, .registerAgain),
        ("человек убрал запись, версия та же", .notRegistered, true, "1.2.0", .permanent, .remember(false)),
        ("человек запретил запись, версия новая", .requiresApproval, true, "1.1.0", .permanent, .remember(false)),
        ("запуск при входе не включали", .notRegistered, false, "1.1.0", .permanent, .remember(false)),
        ("прежняя версия неизвестна", .notFound, nil, nil, .permanent, .remember(false)),
        ("новая версия открыта из образа", .notFound, true, "1.1.0", .diskImage, .nothing),
    ]
    for (n, s, w, l, p, want) in table {
        Check.ok("запуск при входе: \(n) → \(want)", LoginItem.plan(status: s, wanted: w, lastVersion: l, version: "1.2.0", place: p) == want)
    }
}

@MainActor private func updateRules() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func ask(_ code: Int = 200, _ h: [AnyHashable: Any] = [:], _ body: String? = nil, _ e: Error? = nil, have: String = "1.0.1") -> Updates.Answer {
        Updates.read(code: code, headers: h, data: body?.data(using: .utf8), error: e, installed: have, english: true, now: now)
    }
    let rel = "https://github.com/vishnevskyoleg/glowrim/releases/tag/v1.1.0"
    func json(_ tag: String, url: String = rel, assets: String = #"[{"name":"Glowrim.dmg"},{"name":"Glowrim.zip"}]"#) -> String {
        #"{"tag_name":"\#(tag)","html_url":"\#(url)","body":"","assets":\#(assets)}"#
    }
    let next = Updates.Answer.available(version: "1.1.0", notes: "", page: URL(string: rel)!)
    Check.ok("ответ: 1.1.0 для 1.0.1 и 1.0", ask(200, [:], json("v1.1.0")) == next && ask(200, [:], json("v1.1.0"), have: "1.0") == next)
    Check.ok("ответ: та же версия и более старая", ask(200, [:], json("v1.0.1")) == .latest && ask(200, [:], json("v1.0")) == .latest)
    Check.ok("ответ: 1.10 новее 1.9", Version.isNewer("1.10", than: "1.9") && !Version.isNewer("1.1", than: "1.1.0"))
    Check.ok("ответ: черновой тег и тег Windows не считаются последней версией", ask(200, [:], json("v1.2-rc1")) == .broken && ask(200, [:], json("windows-0.2.0")) == .broken)
    Check.ok("ответ: выпуск без DMG", ask(200, [:], json("v0.2.0", assets: #"[{"name":"Glowrim-Setup.exe"}]"#)) == .broken)
    Check.ok("ответ: страница входа гостевой сети", ask(200, [:], "<html>Wi-Fi login</html>") == .broken)
    Check.ok("ответ: пустой, без тега, список", [nil, "", "{}", "[]"].allSatisfy { ask(200, [:], $0) == .broken })
    Check.ok("ответ: 404, 500, 503", [404, 500, 503].allSatisfy { ask($0, [:], "{}") == .broken })
    Check.ok("ответ: лимит со временем", ask(403, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1800000600"]) == .limited(until: now.addingTimeInterval(600)))
    Check.ok("ответ: лимит с Retry-After", ask(429, ["Retry-After": "60"]) == .limited(until: now.addingTimeInterval(60)))
    Check.ok("ответ: лимит с прошедшим временем", ask(403, ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "5"]) == .limited(until: nil))
    Check.ok("ответ: 403 без лимита", ask(403) == .broken)
    Check.ok("ответ: нет сети", ask(0, [:], nil, URLError(.notConnectedToInternet)) == .offline && ask(0, [:], nil, URLError(.cannotFindHost)) == .offline)
    Check.ok("ответ: вовремя не пришел, чужой сертификат", ask(0, [:], nil, URLError(.timedOut)) == .broken && ask(0, [:], nil, URLError(.serverCertificateUntrusted)) == .broken)
    Check.ok("ссылка: чужой адрес не открываем", ["http://github.com/vishnevskyoleg/glowrim/releases/tag/v2", "https://evil.example/x", "file:///etc", nil,
                                               "https://github.com/other/glowrim/releases/tag/v2"].allSatisfy { Updates.page($0) == Links.releases })
    let body = "## What's new\r\n- **Pick** displays, see [docs](https://x.y)\r\n\r\n\r\nTo update: quit\r\n\r\n## Что нового\r\n- Выбор экранов\r\n\r\nhttps://github.com/x"
    Check.ok("текст выпуска: английская половина", Updates.notes(body, english: true) == "What's new\n• Pick displays, see docs\n\nTo update: quit")
    Check.ok("текст выпуска: русская половина", Updates.notes(body, english: false) == "Что нового\n• Выбор экранов")
    Check.ok("текст выпуска: длинный обрезан", Updates.notes(String(repeating: "- a\n", count: 90), english: true).components(separatedBy: "\n").count == 13)

    // окна созданы, но не показаны
    let screen: CGFloat = 640
    for a: Updates.Answer in [.latest, next, .offline, .limited(until: now), .limited(until: nil), .broken,
                              .available(version: "9.9", notes: Updates.notes(String(repeating: "- " + String(repeating: "слово ", count: 60) + "\n", count: 90), english: true), page: Links.releases)] {
        let (w, open) = Updates.alert(for: a); w.layout()
        Check.ok("окно ответа: \(w.messageText), \(Int(w.window.frame.height)) pt, на экране нет", w.window.frame.height < screen && !w.window.isVisible)
        Check.ok("окно ответа: кнопка со ссылкой есть, только если есть куда вести", (open == nil) == (a == .latest) && w.buttons.count == (open == nil ? 1 : 2))
    }
}
