// Glowrim: фотореалистичная гирлянда по периметру экранов, поверх окон, клики насквозь.
// Здесь только запуск: проверки собирают все файлы, кроме этого.
import AppKit

// Защита от второго экземпляра: остается одна копия (Copy.beats). Уступившая просит оставшуюся показать настройки и выходит.
if !Copy.claim() {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.glowrim.showSettings"), object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)       // значок в Dock при запуске; после закрытия окна остается строка меню
let delegate = AppDelegate()
app.delegate = delegate
LoginItem.syncAfterLaunch()
app.run()
