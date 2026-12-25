import AppKit
import ServiceManagement

// MARK: - Установка: откуда открыта программа, вторая копия, запуск при входе после обновления
//
// Решения (Place.of, Copy.beats, LoginItem.plan) — чистые функции, их проверяет tools/selfcheck/installcheck.swift.
// Сама себя в «Программы» программа не переносит и отметку загрузки с себя не снимает: это решает человек.

/// Откуда открыта программа.
enum Place: Equatable {
    /// Образ диска или другой том только для чтения: после извлечения по этому пути ничего нет.
    case diskImage
    /// Временная копия macOS: так открываются скачанные программы, которые не перетаскивали в Finder.
    case translocated
    case downloads
    case trash
    /// «Программы», внешний диск, любая другая постоянная папка.
    case permanent

    static func of(path: String, readOnlyVolume: Bool, home: String = NSHomeDirectory()) -> Place {
        if path.contains("/AppTranslocation/") { return .translocated }
        if readOnlyVolume { return .diskImage }
        if path.contains("/.Trash/") || path.contains("/.Trashes/") { return .trash }
        if path.hasPrefix(home + "/Downloads/") { return .downloads }
        return .permanent
    }

    static func of(bundle url: URL) -> Place {
        let real = url.resolvingSymlinksInPath()
        var fs = statfs()
        let readOnly = statfs(real.path, &fs) == 0 && fs.f_flags & UInt32(MNT_RDONLY) != 0
        return of(path: real.path, readOnlyVolume: readOnly)
    }

    static let current = Place.of(bundle: Bundle.main.bundleURL)
}

/// Запущенная копия программы. Из двух копий остается одна, и обе приходят к одному ответу, даже если открыты одновременно.
struct Copy {
    var pid: pid_t
    var version: String
    var place: Place
    /// Время запуска процесса, секунды.
    var started: Double

    /// Остается новая версия; из одинаковых — та, что стоит на постоянном месте; из равных — открытая раньше.
    func beats(_ o: Copy) -> Bool {
        if Version.isNewer(version, than: o.version) { return true }
        if Version.isNewer(o.version, than: version) { return false }
        if (place == .permanent) != (o.place == .permanent) { return place == .permanent }
        return started != o.started ? started < o.started : pid < o.pid
    }

    static func startTime(of pid: pid_t) -> Double {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return .greatestFiniteMagnitude }
        let t = info.kp_proc.p_un.__p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
    }

    static func others() -> [(app: NSRunningApplication, copy: Copy)] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != me && !$0.isTerminated }.map { app in
            // Info.plist читаем с диска: Bundle(url:) запоминает прежнее содержимое
            let plist = app.bundleURL.flatMap { NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist")) }
            return (app, Copy(pid: app.processIdentifier, version: plist?["CFBundleShortVersionString"] as? String ?? "",
                              place: app.bundleURL.map(Place.of(bundle:)) ?? .permanent, started: startTime(of: app.processIdentifier)))
        }
    }

    /// true — эта копия работает дальше. false — работает другая: она покажет настройки, а этой пора выйти.
    /// Вызывать до чтения настроек: прежняя копия успевает дописать свои.
    static func claim() -> Bool {
        let pid = ProcessInfo.processInfo.processIdentifier
        let me = Copy(pid: pid, version: AppName.version, place: .current, started: startTime(of: pid))
        var running = others().map(\.copy)
        // Список программ macOS обновляет с опозданием, и только что открытой копии в нем может не быть. Файл не опаздывает.
        if !Lock.take(me), let holder = Lock.holder(), !running.contains(where: { $0.pid == holder.pid }) { running.append(holder) }
        if running.contains(where: { !me.beats($0) }) { Lock.release(); return false }
        let pids = running.map(\.pid)
        pids.forEach { if NSRunningApplication(processIdentifier: $0)?.terminate() != true { kill($0, SIGTERM) } }
        if !wait(pids, seconds: 4) {
            pids.forEach { if alive($0) { kill($0, SIGKILL) } }
            // Остаемся в любом случае. Другая уже уступила или снята; выйти и этой значит не оставить ни одной.
            _ = wait(pids, seconds: 2)
        }
        _ = Lock.take(me)
        return true
    }

    /// Файл, который держит работающая копия, с записью о ней. Ядро отпускает его само, когда программа выходит или падает.
    enum Lock {
        private static var file: Int32 = -1
        private static var path: String { NSTemporaryDirectory() + (Bundle.main.bundleIdentifier ?? "glowrim") + ".lock" }

        /// true — файл у этой копии.
        static func take(_ c: Copy) -> Bool {
            if file >= 0 { return true }
            let f = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
            guard f >= 0 else { return false }
            guard flock(f, LOCK_EX | LOCK_NB) == 0 else { close(f); return false }
            file = f
            let text = Array("\(c.pid) \(c.place == .permanent ? 1 : 0) \(c.version) \(c.started.bitPattern)\n".utf8)
            ftruncate(f, 0)
            pwrite(f, text, text.count, 0)
            return true
        }

        /// Чей файл. Запись появляется сразу после захвата, поэтому недолго ждем ее; nil — файл освободился или не читается.
        /// Время запуска сверяем: до новой записи в файле лежит старая, а ее номер процесса мог достаться чужой программе.
        static func holder() -> Copy? {
            for _ in 0..<20 {
                let p = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(whereSeparator: \.isWhitespace)
                if p.count == 4, let pid = pid_t(p[0]), pid != getpid(), alive(pid), UInt64(p[3]) == startTime(of: pid).bitPattern {
                    return Copy(pid: pid, version: String(p[2]), place: p[1] == "1" ? .permanent : .diskImage, started: startTime(of: pid))
                }
                usleep(50_000)
            }
            return nil
        }

        static func release() { if file >= 0 { close(file); file = -1 } }
    }

    private static func alive(_ pid: pid_t) -> Bool {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return false }
        return Int32(info.kp_proc.p_stat) != SZOMB
    }
    private static func wait(_ pids: [pid_t], seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while pids.contains(where: alive) {
            if Date() > end { return false }
            usleep(50_000)
        }
        return true
    }
}

/// Номер версии: только цифры и точки. «1.0.2-rc1» и «windows-0.2.0» не версии этой программы.
enum Version {
    static func parts(_ s: String) -> [Int]? {
        let p = s.split(separator: ".", omittingEmptySubsequences: false).map { $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        return p.contains { $0 == nil } ? nil : p.compactMap { $0 }
    }
    static func isNewer(_ a: String, than b: String) -> Bool {
        guard let x = parts(a), let y = parts(b) else { return false }
        for i in 0..<max(x.count, y.count) {
            let u = i < x.count ? x[i] : 0, v = i < y.count ? y[i] : 0
            if u != v { return u > v }
        }
        return false
    }
}

/// Запуск при входе. Подпись программы ad hoc, поэтому для macOS каждая версия — новая программа,
/// и после обновления запись о запуске может пропасть. Тогда выбор человека восстанавливается, один раз на версию.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// nil — получилось, иначе объяснение для человека.
    static func set(_ on: Bool) -> String? {
        if on, let why = refusal(.current) { return why }
        let service = SMAppService.mainApp
        do {
            if on { try service.register() }
            else if service.status == .enabled || service.status == .requiresApproval { try service.unregister() }
        } catch {
            // запись запрещена в Системных настройках: подсказка ниже полезнее текста ошибки
            if !(on && service.status == .requiresApproval) {
                return (Loc.english ? "Failed: " : "Не получилось: ") + error.localizedDescription
            }
        }
        remember(on)
        if on && service.status == .requiresApproval {
            return Loc.english ? "Allow Glowrim in System Settings › General › Login Items."
                               : "Разрешите Glowrim в «Системных настройках»: «Основные» › «Объекты входа»."
        }
        return nil
    }

    /// Почему отсюда запуск при входе не включить. nil — можно.
    static func refusal(_ place: Place) -> String? {
        place == .permanent ? nil
            : L("Перетащите Glowrim в «Программы», откройте оттуда и включите запуск при входе в настройках. Из образа диска или «Загрузок» он не сработает.")
    }

    // MARK: После обновления

    private static let wantedKey = "launchAtLogin", versionKey = "lastVersion"
    enum Step: Equatable {
        /// Записать, что есть на самом деле: человек мог поменять это в Системных настройках.
        case remember(Bool)
        case registerAgain
        case nothing
    }

    static func plan(status: SMAppService.Status, wanted: Bool?, lastVersion: String?, version: String, place: Place) -> Step {
        guard place == .permanent else { return .nothing }
        switch status {
        case .enabled: return .remember(true)
        case .requiresApproval: return .remember(false)      // запрещено человеком, не спорим
        default:
            let updated = lastVersion != nil && lastVersion != version
            return updated && wanted == true ? .registerAgain : .remember(false)
        }
    }

    private static func remember(_ on: Bool) {
        guard !Settings.isTestRun else { return }
        UserDefaults.standard.set(on, forKey: wantedKey)
    }

    /// Раз за запуск, в фоне: сразу после входа в систему служба отвечает медленно.
    static func syncAfterLaunch() {
        guard !Settings.isTestRun else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
            let d = UserDefaults.standard
            let step = plan(status: SMAppService.mainApp.status, wanted: d.object(forKey: wantedKey) as? Bool,
                            lastVersion: d.string(forKey: versionKey), version: AppName.version, place: .current)
            switch step {
            case .remember(let on): remember(on)
            case .registerAgain: try? SMAppService.mainApp.register()      // не вышло: следующий запуск запишет «выключено»
            case .nothing: return
            }
            d.set(AppName.version, forKey: versionKey)
        }
    }
}
