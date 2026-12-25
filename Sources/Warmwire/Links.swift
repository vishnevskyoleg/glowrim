import AppKit

// MARK: - Ссылки: сеть только по нажатию «Проверить обновления» (Updates.swift), без телеметрии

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
    /// Лента обновлений — последний релиз GitHub (tag_name «v1.0.1», html_url, body, assets). Запрос только по нажатию.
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

        @objc func checkUpdates() { Updates.check() }
    }
}
