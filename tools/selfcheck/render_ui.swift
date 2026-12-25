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
    func screen(_ id: String, _ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, main: Bool = false, notch: Bool = false) -> DisplayInfo {
        let f = CGRect(x: x, y: y, width: w, height: h)
        return DisplayInfo(id: id, name: name, frame: f, visibleFrame: f, safeTop: notch ? 32 : 0, isBuiltin: notch, isMain: main)
    }
    let mac = screen("mac", "Built-in Retina Display", 0, 0, 1512, 982, main: true, notch: true)
    let three = [mac, screen("dell", "DELL U2723QE", 1512, -200, 2560, 1440), screen("lg", "LG HDR 4K", -1440, -600, 1440, 2560)]
    let ideal = SettingsView.idealSize
    for dark in [true, false] {
        let theme = dark ? "dark" : "light"
        status.displays = [mac]
        for tab in SettingsTab.allCases {
            status.settingsTab = tab
            shot(SettingsView(settings: settings, models: models), size: ideal, dark: dark, "\(out)/settings-\(tab.rawValue + 1)-\(theme).png")
        }
        shot(WelcomeView(settings: settings, models: models) { _ in }, size: NSSize(width: 520, height: 470), dark: dark, "\(out)/welcome-\(theme).png")
        shot(WelcomeView(settings: settings, models: models, onDone: { _ in }, refusal: LoginItem.refusal(.diskImage)), size: NSSize(width: 520, height: 530), dark: dark,
             "\(out)/welcome-dmg-\(theme).png")
        // три монитора, один выключен, четвертый запомнен и отключен; надпись и занятые клавиши
        status.displays = three
        settings.displayMode = .chosen; settings.displaysOff = ["lg", "old"]; settings.displayNames = ["old": "Studio Display"]; settings.sign = .wire
        status.settingsTab = .displays
        shot(SettingsView(settings: settings, models: models), size: ideal, dark: dark, "\(out)/displays-3-\(theme).png")
        settings.menuBarIcon = false; status.toggleKeyTaken = true; status.reasonText = L("Спрятана: полноэкранное приложение")
        status.settingsTab = .behavior
        shot(SettingsView(settings: settings, models: models), size: ideal, dark: dark, "\(out)/behavior-problems-\(theme).png")
        // низкий экран: окно короче, вкладка прокручивается
        status.settingsTab = .garland
        shot(SettingsView(settings: settings, models: models), size: NSSize(width: ideal.width, height: 520), dark: dark, "\(out)/low-\(theme).png")
        settings.displayMode = .all; settings.displaysOff = []; settings.displayNames = [:]; settings.sign = .none
        settings.menuBarIcon = true; status.toggleKeyTaken = false; status.reasonText = nil
    }
    status.displays = three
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
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    run()
}
