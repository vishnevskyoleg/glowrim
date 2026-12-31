import AppKit
import SwiftUI

// Окно настроек (три вкладки), приветствие и меню из текущего кода вне экрана: окно не выводится
// (политика .prohibited, orderFront не вызывается). Выход: <папка>/settings-<вкладка>-<тема>.png, welcome-*.png, menu.png.
@MainActor func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)); print("ok", path)
}
@MainActor func shot<V: View>(_ v: V, size: NSSize, dark: Bool, _ path: String) {
    let host = NSHostingView(rootView: v.environment(\.controlActiveState, .key).background(dark ? Color(white: 0.16) : Color(white: 0.96)).environment(\.colorScheme, dark ? .dark : .light))
    host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let w = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: true)
    w.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.6)); host.layoutSubtreeIfNeeded()
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    save(rep, path)
}

struct MenuMock: View {
    let menu: NSMenu
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(menu.items.enumerated()), id: \.offset) { _, it in
                if it.isSeparatorItem { Divider().padding(.vertical, 5).padding(.horizontal, 10) }
                else if it.view != nil {
                    HStack { Text(it.title).fontWeight(.semibold); Spacer(); ZStack(alignment: .trailing) { Capsule().fill(Brand.accent).frame(width: 30, height: 18); Circle().fill(.white).frame(width: 16, height: 16).padding(.trailing, 1) } }
                        .font(.system(size: 13)).padding(.horizontal, 14).frame(height: 30)
                } else {
                    HStack(spacing: 6) {
                        Text(it.state == .on ? "✓" : " ").frame(width: 14)
                        if let img = it.image { Image(nsImage: img) }
                        Text(it.title)
                        Spacer(minLength: 30)
                        if !it.keyEquivalent.isEmpty {
                            let m = it.keyEquivalentModifierMask
                            Text((m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") + "⌘" + it.keyEquivalent.uppercased()).foregroundStyle(.secondary)
                        }
                        if it.submenu != nil { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
                    }.font(.system(size: 13)).padding(.horizontal, 10).frame(height: 22)
                }
            }
        }
        .padding(.vertical, 5).frame(minWidth: 290, maxWidth: 310)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.17)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.15)))
        .environment(\.colorScheme, .dark).foregroundStyle(.white)
    }
}

@MainActor func run() {
    let out = CommandLine.arguments[1]
    let settings = Settings()
    let models = Assets().models
    let status = GarlandStatus.shared
    let ideal = SettingsView.idealSize
    for dark in [true, false] {
        let theme = dark ? "dark" : "light"
        status.hasNotch = true
        for tab in SettingsTab.allCases {
            status.settingsTab = tab
            shot(SettingsView(settings: settings, models: models), size: ideal, dark: dark, "\(out)/settings-\(tab.rawValue + 1)-\(theme).png")
        }
        shot(WelcomeView(settings: settings, models: models) { _ in }, size: NSSize(width: 520, height: 470), dark: dark, "\(out)/welcome-\(theme).png")
        shot(WelcomeView(settings: settings, models: models, onDone: { _ in }, refusal: LoginItem.refusal(.diskImage)), size: NSSize(width: 520, height: 530), dark: dark,
             "\(out)/welcome-dmg-\(theme).png")
        // Mac без выреза, надпись включена, а сверху гирлянды нет
        status.hasNotch = false; settings.sign = .marquee; settings.edges = .sidesBottom
        status.settingsTab = .garland
        shot(SettingsView(settings: settings, models: models), size: ideal, dark: dark, "\(out)/sign-hidden-\(theme).png")
        settings.edges = .all
        settings.menuBarIcon = false; status.toggleKeyTaken = true; status.reasonText = L("Спрятана: полноэкранное приложение")
        status.settingsTab = .behavior
        shot(SettingsView(settings: settings, models: models), size: ideal, dark: dark, "\(out)/behavior-problems-\(theme).png")
        // низкий экран: окно короче, вкладка прокручивается
        status.settingsTab = .garland
        shot(SettingsView(settings: settings, models: models), size: NSSize(width: ideal.width, height: 520), dark: dark, "\(out)/low-\(theme).png")
        settings.sign = .none
        settings.menuBarIcon = true; status.toggleKeyTaken = false; status.reasonText = nil
    }
    // Значок строки меню: SVG для макетов, снимки 1x/2x на светлой и темной строке
    let f = { (p: NSPoint) in String(format: "%.3f %.3f", p.x, p.y) }
    var d = "", pt = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<Icons.treePath.elementCount {
        switch Icons.treePath.element(at: i, associatedPoints: &pt) {
        case .moveTo: d += "M" + f(pt[0])
        case .lineTo: d += "L" + f(pt[0])
        case .closePath: d += "Z"
        default: d += "C" + f(pt[0]) + " " + f(pt[1]) + " " + f(pt[2])
        }
    }
    try! "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"18\" height=\"18\" viewBox=\"0 0 18 18\"><path d=\"\(d)\" fill=\"#000\"/></svg>"
        .write(toFile: "\(out)/status-icon.svg", atomically: true, encoding: .utf8)
    for scale in [1, 2] {
        for dark in [false, true] {
            let bar = HStack(spacing: 14) {
                Image(nsImage: Icons.statusIcon()); Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("9:41")
            }
            .font(.system(size: 13)).padding(.horizontal, 10).frame(height: 24)
            .foregroundStyle(dark ? Color.white : Color.black)
            .background(dark ? Color(red: 0.12, green: 0.13, blue: 0.2) : Color(white: 0.93))
            let r = ImageRenderer(content: bar); r.scale = CGFloat(scale)
            if let c = r.cgImage { save(NSBitmapImageRep(cgImage: c), "\(out)/menubar-\(dark ? "dark" : "light")-\(scale)x.png") }
        }
    }
    let mb = MenuBuilder(settings: settings, models: models) {}
    let menu = mb.quickMenu(includeQuit: true)
    let subs = menu.items.compactMap { $0.submenu }
    let all = HStack(alignment: .top, spacing: 16) { MenuMock(menu: menu); VStack(alignment: .leading, spacing: 16) { ForEach(Array(subs.enumerated()), id: \.offset) { _, sm in MenuMock(menu: sm).frame(width: 290) } } }.padding(2)
    let r = ImageRenderer(content: all); r.scale = 2
    if let img = r.nsImage, let t = img.tiffRepresentation, let rep = NSBitmapImageRep(data: t) { save(rep, "\(out)/menu.png") }
}
@MainActor func checkHeader() {
    let settings = Settings()
    settings.enabled = true
    let view = SettingsView(settings: settings, models: Assets().models)
    let available = SettingsView.idealSize
    var failed = false
    for points in [0] + Array(16...22) {
        for calling in [false, true] {
            GarlandStatus.shared.reasonText = calling ? L("Спрятана: впереди программа для звонков") : nil
            let font: Font? = points == 0 ? nil : .system(size: CGFloat(points))
            let host = NSHostingController(rootView: view.settingsHeader.font(font))
            let size = host.sizeThatFits(in: available)
            // A 90 pt header leaves room for the last picker in the 764 pt window.
            // At 21 pt the Russian call status must force a second line, not truncate the caption.
            let needsWrap = Loc.language == .russian && points == 21 && calling
            let fits = size.width == available.width && (74...90).contains(size.height)
                && (!needsWrap || size.height > 78)
            print(fits ? "ok" : "СБОЙ", "header", Loc.language.rawValue, points, calling, size)
            if !fits { failed = true }
        }
    }
    if failed { exit(1) }
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    if CommandLine.arguments.contains("--check-header") { checkHeader() } else { run() }
}
