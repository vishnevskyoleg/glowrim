import AppKit
import SwiftUI

// MARK: - Экраны: вкладка настроек и подменю

extension DisplayMode {
    var title: String { L(["На всех", "Только на главном", "На выбранных"][rawValue]) }
}

/// Строка списка экранов. Собирается из чисел, поэтому проверяется без мониторов.
struct DisplayRow: Identifiable, Equatable {
    var id: String
    var title: String
    var detail: String
    var on: Bool
    var connected = true

    /// Подключенные экраны по порядку macOS, затем запомненные выключенные мониторы, которых сейчас нет.
    static func list(displays: [DisplayInfo], mode: DisplayMode, off: Set<String>, names: [String: String]) -> [DisplayRow] {
        let titles = DisplaySelection.titles(displays)
        let lit = Set(DisplaySelection.active(displays, mode: mode, off: off).map(\.id))
        var rows = displays.map { d in
            DisplayRow(id: d.id, title: titles[d.id] ?? d.name, detail: detail(d), on: lit.contains(d.id))
        }
        if mode == .chosen {
            let here = Set(displays.map(\.id))
            rows += off.subtracting(here).compactMap { id in names[id].map { (id, $0) } }
                .sorted { ($0.1, $0.0) < ($1.1, $1.0) }
                .map { DisplayRow(id: $0.0, title: $0.1, detail: L("Не подключен, выбор запомнен"), on: false, connected: false) }
        }
        return rows
    }

    private static func detail(_ d: DisplayInfo) -> String {
        var parts: [String] = []
        if d.isMain { parts.append(L("Главный")) }
        if d.isBuiltin { parts.append(L("Встроенный")) }
        parts.append("\(Int(d.frame.width)) × \(Int(d.frame.height))")
        return parts.joined(separator: " · ")
    }
}

/// Вкладка «Экраны»: где горит гирлянда, надпись и огни вокруг выреза.
struct DisplaysTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status = GarlandStatus.shared

    var body: some View {
        let all = status.displays
        let rows = DisplayRow.list(displays: all, mode: settings.displayMode, off: settings.displaysOff, names: settings.displayNames)
        // один экран и ничего не меняли: выбирать не из чего
        let choice = all.count > 1 || settings.displayMode != .all
        Form {
            Section {
                if choice {
                    Picker(L("Где горит"), selection: $settings.displayMode) { ForEach(DisplayMode.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented)
                }
                if all.count > 1 {
                    DisplayMap(displays: all, lit: Set(rows.filter(\.on).map(\.id)), titles: DisplaySelection.titles(all))
                        .frame(height: 128).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                ForEach(rows) { r in
                    if choice {
                        Toggle(isOn: Binding(get: { r.on }, set: { settings.setDisplay(r.id, on: $0, among: all) })) {
                            Text(r.title); Text(r.detail).foregroundStyle(Brand.quiet)
                        }
                    } else {
                        LabeledContent { EmptyView() } label: { Text(r.title); Text(r.detail).foregroundStyle(Brand.quiet) }
                    }
                }
            } header: {
                Text(L("Гирлянда на экранах"))
            } footer: {
                Text(footer(all)).font(.caption).foregroundStyle(Brand.quiet).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section(L("Надпись и вырез")) {
                Picker(selection: $settings.sign) {
                    ForEach(SignStyle.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text(L("Надпись"))
                    if let c = signCaption(all) { Text(c).foregroundStyle(Brand.quiet) }
                }
                Toggle(isOn: $settings.notchLights) {
                    Text(L("Огни по контуру выреза камеры"))
                    if !all.contains(where: \.hasNotch) { Text(L("У подключенных экранов нет выреза")).foregroundStyle(Brand.quiet) }
                }
                .disabled(!all.contains(where: \.hasNotch))
            }
        }
        .formStyle(.grouped)
    }

    private func footer(_ all: [DisplayInfo]) -> String {
        if all.count < 2 && settings.displayMode == .all { return L("Подключите второй монитор, и здесь можно будет выбрать, где горит гирлянда.") }
        switch settings.displayMode {
        case .all: return L("Новый монитор получит гирлянду сразу.")
        case .main: return L("Главный экран выбирают в Системных настройках, раздел «Мониторы».")
        case .chosen: return L("Glowrim помнит выбор для каждого монитора, даже если его отключить. На новом мониторе гирлянда загорится сразу.")
        }
    }

    private func signCaption(_ all: [DisplayInfo]) -> String? {
        guard settings.sign != .none else { return nil }
        if !settings.edges.top { return L("Видна, когда гирлянда есть сверху") }
        let lit = DisplaySelection.active(all, mode: settings.displayMode, off: settings.displaysOff)
        guard all.count > 1, let host = DisplaySelection.signHost(lit), let t = DisplaySelection.titles(all)[host.id] else { return nil }
        return LF("Экран: %@", t)
    }
}

/// Как стоят мониторы: пропорции и взаимное положение настоящие, у экранов с гирляндой янтарная рамка.
struct DisplayMap: View {
    let displays: [DisplayInfo]
    let lit: Set<String>
    let titles: [String: String]
    @Environment(\.colorScheme) private var scheme

    /// Рамки экранов в прямоугольнике size, ось y вниз.
    static func rects(_ frames: [CGRect], in size: CGSize) -> [CGRect] {
        guard let first = frames.first else { return [] }
        let all = frames.dropFirst().reduce(first) { $0.union($1) }
        guard all.width > 0, all.height > 0 else { return frames.map { _ in .zero } }
        let k = min(size.width / all.width, size.height / all.height)
        let dx = (size.width - all.width * k) / 2, dy = (size.height - all.height * k) / 2
        return frames.map { CGRect(x: dx + ($0.minX - all.minX) * k, y: dy + (all.maxY - $0.maxY) * k, width: $0.width * k, height: $0.height * k) }
    }

    var body: some View {
        GeometryReader { g in
            let r = DisplayMap.rects(displays.map(\.frame), in: g.size)
            ForEach(Array(displays.enumerated()), id: \.element.id) { i, d in
                let on = lit.contains(d.id)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.secondary.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(on ? Brand.lamp(scheme) : Color.secondary.opacity(0.45), lineWidth: on ? 3 : 1))
                    .overlay(Text(titles[d.id] ?? d.name).font(.caption).lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                        .foregroundStyle(on ? Color.primary : Brand.quiet).padding(5))
                    .frame(width: max(r[i].width - 3, 1), height: max(r[i].height - 3, 1))
                    .position(x: r[i].midX, y: r[i].midY)
            }
        }
        .accessibilityHidden(true)      // то же самое словами в списке ниже
    }
}

extension MenuBuilder {
    /// «Экраны › На всех»: только когда есть из чего выбирать.
    func displaysItem() -> NSMenuItem? {
        let all = GarlandStatus.shared.displays
        guard all.count > 1 else { return nil }
        let top = NSMenuItem(title: "\(L("Экраны")) › \(settings.displayMode.title)", action: nil, keyEquivalent: "")
        let sub = NSMenu(title: L("Экраны"))
        for m in DisplayMode.allCases {
            let it = item(m.title, #selector(pickDisplayMode(_:)))
            it.tag = m.rawValue
            it.state = m == settings.displayMode ? .on : .off
            sub.addItem(it)
        }
        sub.addItem(.separator())
        for r in DisplayRow.list(displays: all, mode: settings.displayMode, off: settings.displaysOff, names: [:]) {
            let it = item(r.title, #selector(toggleDisplay(_:)))
            it.representedObject = r.id
            it.state = r.on ? .on : .off
            sub.addItem(it)
        }
        top.submenu = sub
        return top
    }
    @objc func pickDisplayMode(_ s: NSMenuItem) {
        if let m = DisplayMode(rawValue: s.tag) { settings.displayMode = m }
    }
    @objc func toggleDisplay(_ s: NSMenuItem) {
        guard let id = s.representedObject as? String else { return }
        settings.setDisplay(id, on: s.state != .on, among: GarlandStatus.shared.displays)
    }
}
