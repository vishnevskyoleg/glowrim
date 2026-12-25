import AppKit

// MARK: - Ссылки и обновления: сеть только по нажатию «Проверить обновления», без телеметрии

/// Все внешние адреса приложения — здесь и только здесь: репо, DMG и поддержка в одном месте.
///
/// Исходный код и загрузка ведут на GitHub.
/// Страницы `lovelyfriendly.com/garland` пока нет (404): до ее выхода `pageLive = false` и «Сайт» ведет на репо.
/// Страницы поддержки автора пока нет: пока `supportAddress` пустой,
/// строка «Поддержать автора» скрыта.
/// Те же адреса стоят в README: при замене менять и там.
enum Links {
    /// Репо и релизы открыты.
    static let published = true

    static let owner = "vishnevskyoleg"
    static let repoName = "glowrim"
    /// Открыта ли страница Glowrim на lovelyfriendly.com.
    static let pageLive = false
    static let page = URL(string: "https://lovelyfriendly.com/garland")!
    /// «Сайт»: своя страница, а пока ее нет — репо на GitHub.
    static var site: URL { pageLive ? page : repo }
    static var siteTitle: String { pageLive ? "lovelyfriendly.com/garland" : L("Glowrim на GitHub") }
    /// Адрес страницы поддержки целиком, с https. Единственная настройка поддержки: пусто — строка скрыта.
    static let supportAddress = ""
    static let support: URL? = supportAddress.isEmpty ? nil : URL(string: supportAddress)
    /// «Автор»: личный сайт автора.
    static let author = URL(string: "https://lovelyfriendly.com/")!
    /// Исходный код.
    static let repo = URL(string: "https://github.com/\(owner)/\(repoName)")!
    /// Страница последнего Release: туда ведет окно «Не удалось проверить обновления».
    static let releases = URL(string: "https://github.com/\(owner)/\(repoName)/releases/latest")!
    /// Скачать DMG: последний Release.
    static let download = URL(string: "https://github.com/\(owner)/\(repoName)/releases/latest/download/Glowrim.dmg")!
    /// Лента обновлений — последний релиз GitHub (tag_name «v1.0.1», html_url, body). Запрос только по нажатию.
    static let feed = URL(string: "https://api.github.com/repos/\(owner)/\(repoName)/releases/latest")!

    /// Запрос обновлений: приложение сообщает только свою версию. Язык задан явно, иначе система подставит язык Mac.
    static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.setValue("Glowrim/\(AppName.version)", forHTTPHeaderField: "User-Agent")
        r.setValue("en", forHTTPHeaderField: "Accept-Language")
        return r
    }

    final class Handler: NSObject {
        static let shared = Handler()

        @objc func support() { if let u = Links.support { NSWorkspace.shared.open(u) } }
        @objc func website() { NSWorkspace.shared.open(Links.site) }
        @objc func author() { NSWorkspace.shared.open(Links.author) }
        @objc func source() { NSWorkspace.shared.open(Links.repo) }

        @objc func checkUpdates() {
            let session = URLSession(configuration: .ephemeral)      // разовая сессия: без cookies и кеша на диске
            session.dataTask(with: Links.request(Links.feed)) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let info = code == 200 ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } : nil
                DispatchQueue.main.async { Handler.showResult(info: info, failed: err != nil || info == nil) }
            }.resume()
            session.finishTasksAndInvalidate()
        }

        /// Тег только из цифр и точек («1.0.2»): черновые вроде «1.0.2-rc1» пользователям не предлагаем.
        static func isNewer(_ a: String, than b: String) -> Bool {
            func parts(_ s: String) -> [Int]? {
                let p = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
                return p.contains { $0 == nil } ? nil : p.compactMap { $0 }
            }
            guard let x = parts(a), let y = parts(b) else { return false }
            for i in 0..<max(x.count, y.count) {
                let u = i < x.count ? x[i] : 0, v = i < y.count ? y[i] : 0
                if u != v { return u > v }
            }
            return false
        }

        static func showResult(info: [String: Any]?, failed: Bool) {
            let a = NSAlert()
            NSApp.activate(ignoringOtherApps: true)
            if failed {
                // нет сети или GitHub не ответил — предлагаем страницу последнего выпуска
                a.messageText = L("Не удалось проверить обновления")
                a.informativeText = L("Проверьте подключение к интернету. Последняя версия всегда есть на GitHub.")
                a.addButton(withTitle: L("Открыть GitHub"))
                a.addButton(withTitle: L("Не сейчас"))
                if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Links.releases) }
                return
            } else if let tag = (info?["tag_name"] as? String) ?? (info?["version"] as? String),
                      case let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, isNewer(v, than: AppName.version) {
                a.messageText = "\(L("Доступна версия")) \(v)"
                a.informativeText = (info?["body"] as? String) ?? (info?["notes"] as? String) ?? ""
                a.addButton(withTitle: L("Скачать"))
                a.addButton(withTitle: L("Не сейчас"))
                if a.runModal() == .alertFirstButtonReturn {
                    let u = ((info?["html_url"] as? String) ?? (info?["url"] as? String)).flatMap(URL.init(string:)) ?? Links.download
                    NSWorkspace.shared.open(u)
                }
                return
            } else {
                a.messageText = L("Установлена последняя версия")
                a.informativeText = "Glowrim \(AppName.version)"
            }
            a.runModal()
        }
    }
}
