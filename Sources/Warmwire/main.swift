// Glowrim: фотореалистичная гирлянда по периметру экранов, поверх окон, клики насквозь.
// Здесь только запуск: проверки собирают все файлы, кроме этого.
import AppKit

// Защита от второго экземпляра: просим уже запущенный показать настройки и выходим.
if let me = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: me).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.glowrim.showSettings"), object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)       // значок в Dock при запуске; после закрытия окна остается строка меню
let delegate = AppDelegate()
app.delegate = delegate
app.run()
