import AppKit
import SwiftUI

// Окно настроек (три вкладки), приветствие и меню из текущего кода вне экрана: окно не выводится
// (политика .prohibited, orderFront не вызывается). Выход: <папка>/settings-<вкладка>-<тема>.png, welcome-*.png, menu.png.
@MainActor func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)); print("ok", path)
}
@MainActor func shot<V: View>(_ v: V, size: NSSize, dark: Bool, _ path: String) {
    let host = NSHostingView(rootView: v.background(dark ? Color(white: 0.16) : Color(white: 0.96)).environment(\.colorScheme, dark ? .dark : .light))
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
    for dark in [true, false] {
        for tab in SettingsTab.allCases {
            GarlandStatus.shared.settingsTab = tab
            shot(SettingsView(settings: settings, models: models), size: NSSize(width: 660, height: 700), dark: dark,
                 "\(out)/settings-\(tab.rawValue + 1)-\(dark ? "dark" : "light").png")
        }
        shot(WelcomeView(settings: settings, models: models) { _ in }, size: NSSize(width: 520, height: 470), dark: dark,
             "\(out)/welcome-\(dark ? "dark" : "light").png")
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
