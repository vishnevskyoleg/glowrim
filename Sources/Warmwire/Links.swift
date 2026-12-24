import AppKit

// MARK: - Ссылки и обновления: сеть только по нажатию «Проверить обновления», без телеметрии

/// Все внешние адреса приложения — здесь и только здесь (разбор командой 24.12: репо, DMG и оплата в одном конфиге).
///
/// До публикации репо и Release (`published = false`) все кнопки ведут на свой адрес `lovelyfriendly.com/garland`
/// с якорем, а не на github.com, где пока 404. Оплата всегда идет через свой адрес `#support`: сервис оплаты
/// (Ko-fi, CloudTips, Gumroad) меняется на странице сайта без обновления приложения.
/// После публикации: `published = true`, пересобрать (`release/make-release.sh`). Проверка совпадения адресов
/// в README, FUNDING и пресс-ките: `python3 release/tools/check_links.py`.
enum Links {
    /// Репо `github.com/vishnevskyoleg/glowrim` и Release v1.0 опубликованы.
    static let published = false

    static let owner = "vishnevskyoleg"
    static let repoName = "glowrim"
    static let site = URL(string: "https://lovelyfriendly.com/garland")!
    /// «Поддержать автора»: блок оплаты на своей странице (Ko-fi для мира, CloudTips для РФ).
    static let support = URL(string: "https://lovelyfriendly.com/garland#support")!
    static let githubRepo = URL(string: "https://github.com/\(owner)/\(repoName)")!
    static let githubDMG = URL(string: "https://github.com/\(owner)/\(repoName)/releases/latest/download/Glowrim.dmg")!

    /// Исходный код: до публикации — сайт, после — репо.
    static var repo: URL { published ? githubRepo : URL(string: "https://lovelyfriendly.com/garland#source")! }
    /// Скачать DMG: до публикации — сайт, после — последний Release.
    static var download: URL { published ? githubDMG : URL(string: "https://lovelyfriendly.com/garland#download")! }
    /// Лента обновлений — последний релиз GitHub (tag_name «v1.0.1», html_url, body). Запрос только по нажатию.
    static let feed = URL(string: "https://api.github.com/repos/\(owner)/\(repoName)/releases/latest")!

    final class Handler: NSObject {
        static let shared = Handler()

        @objc func support() { NSWorkspace.shared.open(Links.support) }
        @objc func website() { NSWorkspace.shared.open(Links.site) }
        @objc func source() { NSWorkspace.shared.open(Links.repo) }

        @objc func checkUpdates() {
            var req = URLRequest(url: Links.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            req.setValue("Glowrim/\(AppName.version)", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let info = code == 200 ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } : nil
                DispatchQueue.main.async { Handler.showResult(info: info, failed: err != nil || info == nil) }
            }.resume()
        }

        static func isNewer(_ a: String, than b: String) -> Bool {
            let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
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
                // ленты нет (сеть или репо еще не опубликован) — предлагаем сайт, где лежит последняя версия
                a.messageText = L("Не удалось проверить обновления")
                a.informativeText = L("Проверьте подключение к интернету. Последняя версия всегда есть на сайте.")
                a.addButton(withTitle: L("Открыть сайт"))
                a.addButton(withTitle: L("Не сейчас"))
                if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Links.download) }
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
