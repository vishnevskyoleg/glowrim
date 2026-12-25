import AppKit

// MARK: - Проверка обновлений: один запрос по нажатию, ответ разбирается без сети и окон (Updates.read)

enum Updates {
    enum Answer: Equatable {
        case latest
        case available(version: String, notes: String, page: URL)
        /// Mac не в сети или адрес не находится.
        case offline
        /// GitHub ограничивает число запросов с одного адреса: до времени, если он его назвал.
        case limited(until: Date?)
        /// GitHub ответил ошибкой, не ответил вовремя или пришло не то: гостевая сеть, выпуск без файла для Mac.
        case broken
    }

    static func read(code: Int, headers: [AnyHashable: Any], data: Data?, error: Error?, installed: String,
                     english: Bool = Loc.english, now: Date = Date()) -> Answer {
        if let e = error as? URLError {
            switch e.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
                 .dataNotAllowed, .internationalRoamingOff: return .offline
            default: return .broken
            }
        }
        if error != nil { return .broken }
        func number(_ name: String) -> Double? {
            headers.first { ($0.key as? String)?.lowercased() == name }.flatMap { Double("\($0.value)") }
        }
        if code == 429 || (code == 403 && (number("x-ratelimit-remaining") == 0 || number("retry-after") != nil)) {
            let at = number("retry-after").map { now.addingTimeInterval($0) }
                ?? number("x-ratelimit-reset").map { Date(timeIntervalSince1970: $0) }
            return .limited(until: at.flatMap { $0 > now && $0 < now.addingTimeInterval(86400) ? $0 : nil })
        }
        guard code == 200, let data, let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = info["tag_name"] as? String else { return .broken }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard Version.parts(version) != nil else { return .broken }
        // В репозитории может появиться выпуск для другой системы: без DMG это не обновление для Mac
        if let files = info["assets"] as? [[String: Any]],
           !files.contains(where: { ($0["name"] as? String)?.lowercased().hasSuffix(".dmg") == true }) { return .broken }
        guard Version.isNewer(version, than: installed) else { return .latest }
        return .available(version: version, notes: notes(info["body"] as? String ?? "", english: english), page: page(info["html_url"] as? String))
    }

    /// Открываем только страницу выпуска своего репозитория, иначе последний выпуск.
    static func page(_ s: String?) -> URL {
        guard let s, let u = URL(string: s), u.scheme == "https", u.host == "github.com",
              u.path.hasPrefix(Links.repo.path + "/releases/") else { return Links.releases }
        return u
    }

    /// Текст выпуска для окна: половина на нужном языке, без разметки и коротко.
    static func notes(_ body: String, english: Bool) -> String {
        let all = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var lines = all
        if let ru = all.firstIndex(where: { $0.contains("Что нового") }) {
            lines = english && ru > 0 ? Array(all[..<ru]) : Array(all[ru...])
        }
        var out: [String] = []
        for raw in lines {
            var t = raw.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("<") || t.hasPrefix("---") || t.hasPrefix("http") { continue }
            while t.hasPrefix("#") { t.removeFirst() }
            if t.hasPrefix("- ") || t.hasPrefix("* ") { t = "• " + t.dropFirst(2) }
            t = t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if t.isEmpty && (out.last ?? "").isEmpty { continue }
            out.append(t.count > 220 ? t.prefix(219) + "…" : t)
        }
        // окно должно поместиться на экран ноутбука: до 12 строк и до 700 знаков
        var room = 700
        let kept = out.prefix(12).prefix { room -= $0.count; return room >= 0 }
        if kept.count < out.count { out = kept + ["…"] }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.joined(separator: "\n")
    }

    // MARK: Запрос и окно

    private static var busy = false

    /// Второе нажатие, пока идет запрос или открыто окно с ответом, ничего не делает.
    static func check() {
        guard !busy else { return }
        busy = true
        fetch(Links.feed) { show($0); busy = false }
    }

    /// Ответ приходит в главный поток.
    static func fetch(_ url: URL, done: @escaping (Answer) -> Void) {
        let c = URLSessionConfiguration.ephemeral      // разовая сессия: без cookies и кеша на диске
        c.timeoutIntervalForResource = 20
        let session = URLSession(configuration: c)
        session.dataTask(with: Links.request(url)) { data, resp, err in
            let r = resp as? HTTPURLResponse
            let answer = read(code: r?.statusCode ?? 0, headers: r?.allHeaderFields ?? [:], data: data, error: err, installed: AppName.version)
            DispatchQueue.main.async { done(answer) }
        }.resume()
        session.finishTasksAndInvalidate()
    }

    /// Окно ответа, еще не показанное, и адрес главной кнопки.
    static func alert(for answer: Answer) -> (alert: NSAlert, open: URL?) {
        let a = NSAlert()
        var open: URL? = Links.releases
        var button = L("Открыть GitHub")
        a.messageText = L("Не удалось проверить обновления")
        switch answer {
        case .latest:
            a.messageText = L("Установлена последняя версия")
            a.informativeText = "Glowrim \(AppName.version)"
            open = nil
        case .available(let version, let notes, let page):
            a.messageText = "\(L("Доступна версия")) \(version)"
            a.informativeText = notes
            open = page
            button = L("Скачать")
        case .offline:
            a.informativeText = L("Проверьте подключение к интернету. Последняя версия всегда есть на GitHub.")
        case .limited(let until):
            let time = until.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) }
            a.informativeText = Loc.english
                ? "GitHub limits how many checks one network can make. Try again \(time.map { "after \($0)" } ?? "later") or open the release page."
                : "GitHub ограничивает число проверок из одной сети. Повторите \(time.map { "после \($0)" } ?? "позже") или откройте страницу выпуска."
        case .broken:
            a.informativeText = Loc.english ? "No usable answer from GitHub. Try again later or open the release page."
                                            : "От GitHub не пришло нужного ответа. Повторите позже или откройте страницу выпуска."
        }
        if open != nil {
            a.addButton(withTitle: button)
            a.addButton(withTitle: L("Не сейчас"))
        } else {
            a.addButton(withTitle: "OK")
        }
        return (a, open)
    }

    private static func show(_ answer: Answer) {
        let (a, open) = alert(for: answer)
        NSApp.activate(ignoringOtherApps: true)
        a.window.level = AppDelegate.aboveGarland      // окно настроек стоит на этом же уровне и закрыло бы ответ
        if a.runModal() == .alertFirstButtonReturn, let open { NSWorkspace.shared.open(open) }
    }
}
