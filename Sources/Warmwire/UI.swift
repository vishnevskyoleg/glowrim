import AppKit
import ServiceManagement
import SwiftUI

/// Цвета бренда Glowrim — те же токены, что в `бренд/tokens/glowrim-tokens.json` (разбор командой 24.12, бренд п. 7).
/// Красный — знак и главное действие; янтарь и свет — только лампы.
enum Brand {
    /// brand/red-600 oklch(0.55 0.20 26) = #CC272B
    static let accent = Color(red: 0.800, green: 0.153, blue: 0.169)
    /// brand/glow oklch(0.92 0.09 80) = #FFDFA0 — огонь в схемах режимов
    static let glow = Color(red: 1.0, green: 0.875, blue: 0.627)
}

// MARK: - Окно настроек: три вкладки без прокрутки, любое изменение сразу на экране, наведение — живой предпросмотр

enum SettingsTab: Int, CaseIterable, Identifiable {
    case garland = 0, behavior, about
    var id: Int { rawValue }
    var title: String { L(["Гирлянда", "Поведение", "О программе"][rawValue]) }
}

/// Предпросмотр при наведении — через 200 мс неподвижного наведения, а не на каждый проход курсора (этап 6).
enum HoverDelay {
    private static var work: DispatchWorkItem?
    static func run(after delay: Double, _ f: @escaping () -> Void) {
        work?.cancel()
        let w = DispatchWorkItem(block: f)
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status = GarlandStatus.shared
    let models: [ModelInfo]

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 12)
            Picker("", selection: $status.settingsTab) {
                ForEach(SettingsTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(.bottom, 12)
            Divider()
            Group {
                switch status.settingsTab {
                case .garland: GarlandTab(settings: settings, models: models)
                case .behavior: BehaviorTab(settings: settings)
                case .about: AboutTab(settings: settings)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .tint(Brand.accent)
        .frame(width: 660, height: 770)      // без прокрутки: видимая область 13″ MacBook Air около 850 pt
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: Icons.appIcon(size: 44)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppName.value).font(.title2.weight(.semibold))
                Text(L("Новогодняя гирлянда вокруг экрана")).foregroundStyle(.secondary).fixedSize()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                // Показывает настоящее состояние; щелчок возвращает гирлянду (снимает «спрятать на время»)
                Toggle(L("Гирлянда включена"), isOn: Binding(
                    get: { status.visible },
                    set: { on in
                        GarlandController.viaSwitch = true
                        if on { settings.hiddenUntil = nil; settings.enabled = true } else { settings.enabled = false }
                    }))
                    .toggleStyle(.switch).controlSize(.large).fixedSize()
                if let r = status.reasonText { Text(r).font(.caption).foregroundStyle(.secondary).fixedSize() }
                if status.hotkeyFailed { Text(L("Клавиши ⌃⌥⌘G заняты другой программой")).font(.caption).foregroundStyle(.red).fixedSize() }
            }
        }
    }
}

/// Подпись группы: мельче и спокойнее заголовка, чтобы главное (вид и мигание) держало взгляд.
private struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
}

/// Вкладка «Гирлянда»: вид, мигание, размер, яркость, скорость, края.
struct GarlandTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status = GarlandStatus.shared
    let models: [ModelInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: L("Вид"))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(186), spacing: 27), count: 3), spacing: 8) {
                ForEach(models, id: \.id) { m in
                    let selected = settings.model == m.id
                    let locked = settings.isLocked(model: m.id)
                    ModelCard(model: m, selected: selected, locked: locked) {
                        settings.preview(model: nil); if locked { status.showStore = true } else { settings.model = m.id }
                    }
                    .onHover { inside in
                        HoverDelay.run(after: inside && !selected ? 0.2 : 0) { settings.preview(model: inside && !selected ? m.id : nil) }
                    }
                }
            }
            HStack {
                SectionTitle(text: L("Мигание"))
                Spacer()
                CalmButton(settings: settings)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(BlinkMode.ordered) { m in
                    let selected = (settings.isLocked(mode: settings.mode) ? BlinkMode.twinkle : settings.mode) == m
                    let locked = settings.isLocked(mode: m)
                    ModeTile(mode: m, selected: selected, locked: locked) {
                        settings.preview(mode: nil); if locked { status.showStore = true } else { settings.mode = m }
                    }
                    .onHover { inside in
                        HoverDelay.run(after: inside && !selected ? 0.2 : 0) { settings.preview(mode: inside && !selected ? m : nil) }
                    }
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 10) {
                GridRow {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle(text: L("Размер"))
                        TickSlider(value: Binding(get: { Double(settings.thickness.rawValue) },
                                                  set: { settings.thickness = Thickness(rawValue: Int($0.rounded())) ?? .medium }),
                                   range: 0...2, ticks: 3, step: 1, label: L("Размер"), captions: Thickness.allCases.map(\.title))
                    }.frame(width: 284, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle(text: L("Яркость"))
                        TickSlider(value: $settings.brightness, range: 0.3...1.0, ticks: 3, step: nil, label: L("Яркость"))
                    }.frame(width: 284, alignment: .leading)
                }
                GridRow {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle(text: L("Скорость"))
                        Picker(L("Скорость"), selection: $settings.speed) { ForEach(Speed.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle(text: L("Края"))
                        HStack(spacing: 10) {
                            EdgesSchematic(edges: settings.effectiveEdges).frame(width: 40, height: 26)
                            Picker(L("Края"), selection: $settings.edges) { ForEach(Edges.allCases) { Text($0.title).tag($0) } }
                                .pickerStyle(.menu).labelsHidden().fixedSize().disabled(settings.edgesLocked)
                            if settings.edgesLocked { Button { status.showStore = true } label: { LockBadge(small: true) }.buttonStyle(.plain) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .frame(width: 660, alignment: .leading)
    }
}

/// «Потише на час»: кнопка-переключатель с временем окончания; повторный щелчок отменяет. То же имя, что в меню.
struct CalmButton: View {
    @ObservedObject var settings: Settings
    var body: some View {
        let on = settings.calmUntil.map { $0 > Date() } ?? false
        Toggle(isOn: Binding(get: { on }, set: { settings.calmUntil = $0 ? Date().addingTimeInterval(3600) : nil })) {
            if on, let c = settings.calmUntil {
                Text("\(L("Потише на час")) · \(L("до")) \(c.formatted(date: .omitted, time: .shortened))")
            } else {
                Text(L("Потише на час"))
            }
        }
        .toggleStyle(.button).controlSize(.small)
    }
}

/// Превью угла без рамки карточки: картинка 16:9 со скруглением 9 и тонкой обводкой изображения,
/// выбор — кольцом 2 pt с зазором 2 pt и галочкой (разбор 24.12, п. 5: «белая каемка»).
struct ModelCard: View {
    let model: ModelInfo
    let selected: Bool
    let locked: Bool
    var compact = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(nsImage: Icons.corner(model.id)).resizable().aspectRatio(16 / 9, contentMode: .fill)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(scheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.1), lineWidth: 1))
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(selected ? Brand.accent : Color.clear, lineWidth: 2))
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.white, Brand.accent).padding(8)
                        } else if locked {
                            LockBadge().padding(10)
                        }
                    }
                Text(L(model.title)).font(compact ? .caption : .callout).lineLimit(2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.85))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L(model.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Плитка режима: выбранная — мягкая подложка акцента и обводка 1,5 pt, текст основного цвета (контраст ≥ 4,5:1).
struct ModeTile: View {
    let mode: BlinkMode
    let selected: Bool
    let locked: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ModeIcon(mode: mode).frame(width: 64, height: 12)
                Text(mode.title).font(.callout.weight(.medium)).fixedSize()
                Text(mode.caption).font(.caption).foregroundStyle(.secondary).fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Brand.accent.opacity(0.22) : Color.secondary.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Brand.accent : Color.clear, lineWidth: 1.5))
            .foregroundStyle(Color.primary)
            .overlay(alignment: .topTrailing) { if locked { LockBadge(small: true).padding(4) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode.title), \(mode.caption)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Вкладка «Поведение»: надпись, вырез, когда прятать, запуск, значки, клавиши.
struct BehaviorTab: View {
    @ObservedObject var settings: Settings
    @State private var loginOn = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section(L("Надпись и вырез")) {
                Picker(L("Надпись"), selection: $settings.sign) { ForEach(SignStyle.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
                Toggle(L("Огни по контуру выреза камеры"), isOn: $settings.notchLights)
            }
            Section(L("Когда прятать")) {
                Toggle(L("Прятать в полноэкранных приложениях"), isOn: $settings.autoHideFullScreen)
                Toggle(isOn: $settings.hideOnCalls) {
                    Text(L("Прятать, когда впереди Zoom, Teams или FaceTime"))
                    Text(L("Meet в браузере не распознается"))
                }
                .help(L("Звонок в браузере не распознается: спрятать гирлянду можно клавишами ⌃⌥⌘G"))
                Toggle(L("Тише, пока печатаю"), isOn: $settings.calmWhileTyping)
            }
            Section(L("Запуск и значки")) {
                Toggle(L("Запускать при входе в систему"), isOn: Binding(get: { loginOn }, set: { on in
                    loginError = LoginItem.set(on)
                    loginOn = LoginItem.isEnabled
                }))
                if let e = loginError { Text(e).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                Toggle(L("Значок в строке меню"), isOn: $settings.menuBarIcon)
                Toggle(isOn: $settings.dockIcon) {
                    Text(L("Значок в Dock"))
                    if !settings.dockIcon { Text(L("(виден, пока открыто окно)")) }
                }
                if !settings.dockIcon && !StatusVisibility.visible {
                    Text(L("Значка в строке меню не видно — без значка в Dock настройки откроются только клавишами ⌃⌥⌘,"))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Section(L("Клавиши")) {
                LabeledContent(L("Спрятать и показать")) { KeyCaps(keys: ["⌃", "⌥", "⌘", "G"]) }
                LabeledContent(L("Настройки")) { KeyCaps(keys: ["⌃", "⌥", "⌘", ","]) }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }
}

/// Вкладка «О программе»: версия, обновления, сайт, код, поддержка, сброс с подтверждением.
struct AboutTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status = GarlandStatus.shared
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: Icons.appIcon(size: 64)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AppName.value).font(.title3.weight(.semibold))
                        Text("\(L("Версия")) \(AppName.version)").foregroundStyle(.secondary)
                        Text(L("Бесплатно, с открытым кодом. Без разрешений и без аналитики.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                LabeledContent(L("Обновления")) {
                    Button(L("Проверить обновления…")) { Links.Handler.shared.checkUpdates() }
                }
                LabeledContent(L("Сайт")) {
                    Button("lovelyfriendly.com/garland") { Links.Handler.shared.website() }.buttonStyle(.link)
                }
                LabeledContent(L("Исходный код")) {
                    Button(Links.published ? "github.com/\(Links.owner)/\(Links.repoName)" : L("Скоро на GitHub")) { Links.Handler.shared.source() }
                        .buttonStyle(.link)
                }
                LabeledContent(L("Понравилась гирлянда?")) {
                    Button(L("Поддержать автора")) { Links.Handler.shared.support() }
                }
            }
            Section {
                LabeledContent(L("Все настройки по умолчанию")) {
                    Button(L("Сбросить настройки…")) { confirmReset = true }
                }
                if Store.paidEnabled { Button(L("Все гирлянды")) { status.showStore = true } }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .confirmationDialog(L("Сбросить все настройки Glowrim?"), isPresented: $confirmReset) {
            Button(L("Сбросить"), role: .destructive) { settings.resetToDefaults() }
            Button(L("Отмена"), role: .cancel) {}
        } message: {
            Text(L("Вид, мигание, размер и поведение вернутся к исходным."))
        }
    }
}

/// Клавиши в плашках.
struct KeyCaps: View {
    let keys: [String]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { k in
                Text(k).font(.callout.monospaced()).padding(.horizontal, 6).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.18)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Control Option Command \(keys.last ?? "")")
    }
}

/// Ползунок с засечками и подписями; значение применяется сразу при перетаскивании.
struct TickSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let ticks: Int
    let step: Double?
    let label: String
    var captions: [String]? = nil

    private func caption(_ i: Int) -> String {
        if let c = captions { return c[i] }
        let span: Double = range.upperBound - range.lowerBound
        let v: Double = range.lowerBound + span * Double(i) / Double(max(1, ticks - 1))
        return "\(Int((v * 100).rounded()))%"
    }

    var body: some View {
        VStack(spacing: 2) {
            Group {
                if let step { Slider(value: $value, in: range, step: step) } else { Slider(value: $value, in: range) }
            }
            .accessibilityLabel(label)
            HStack {
                ForEach(0..<ticks, id: \.self) { i in
                    if i > 0 { Spacer() }
                    Text(caption(i)).font(.caption).foregroundStyle(.secondary).fixedSize()
                }
            }
        }
    }
}

/// Настоящее состояние гирлянды для окна: видна ли и почему спрятана; заняты ли хоткеи.
final class GarlandStatus: ObservableObject {
    static let shared = GarlandStatus()
    @Published var reasonText: String?
    @Published var visible = true
    @Published var hotkeyFailed = false
    /// Открытая вкладка окна настроек («О программе» из меню).
    @Published var settingsTab: SettingsTab = .garland
    /// Открыть экран «Все гирлянды» (листом на окне настроек — показывает AppDelegate).
    @Published var showStore = false { didSet { if showStore { NotificationCenter.default.post(name: .init("GlowrimShowStore"), object: nil) } } }
}

/// Виден ли значок в строке меню (строка может быть забита, значок уходит за вырез).
enum StatusVisibility { static var visible = true }

/// Живая схема режима: 7 огней мигают по рисунку этого режима (обновление 8 раз в секунду, только пока окно открыто).
/// При «Уменьшить движение» — неподвижная схема.
struct ModeIcon: View {
    let mode: BlinkMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if reduceMotion { ModeIconStatic(mode: mode) } else { live }
    }
    private var live: some View {
        TimelineView(.periodic(from: .now, by: 0.125)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Circle().fill(Brand.glow.opacity(ModeIcon.level(mode, i, t)))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .accessibilityHidden(true)
    }

    static func level(_ m: BlinkMode, _ i: Int, _ t: Double) -> Double {
        let x = Double(i)
        switch m {
        case .steady: return 0.95
        case .breathe: return 0.4 + 0.6 * (0.5 + 0.5 * cos(2 * .pi * t / 4))
        case .chase: let p = (t * 3 - x).truncatingRemainder(dividingBy: 7); return p >= 0 && p < 1.5 ? 1 : 0.3
        case .twinkle: return sin(t * 2.3 + x * 7.1) > 0.55 ? 0.3 : 1
        case .wave: return 0.35 + 0.65 * (0.5 + 0.5 * cos(2 * .pi * (t / 2 - x / 7)))
        case .sparks: return sin(t * 3.1 + x * 11.3) > 0.93 ? 1 : 0.55
        case .candle: return 0.7 + 0.25 * sin(t * 5 + x * 2.2) * cos(t * 2.3 + x)
        case .festive, .shuffle: return (Int(t * 1.5) + i) % 2 == 0 ? 1 : 0.12
        }
    }
}

/// Неподвижная схема режима (при «Уменьшить движение»).
struct ModeIconStatic: View {
    let mode: BlinkMode
    var body: some View {
        let levels: [Double] = {
            switch mode {
            case .steady: return [1, 1, 1, 1, 1, 1, 1]
            case .breathe: return [0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6]
            case .chase: return [0.35, 0.35, 1, 0.8, 0.55, 0.35, 0.35]
            case .twinkle: return [1, 0.35, 1, 1, 0.4, 1, 0.35]
            case .wave: return [0.4, 0.6, 0.85, 1, 0.85, 0.6, 0.4]
            case .sparks: return [0.6, 0.6, 1, 0.6, 0.6, 0.6, 0.6]
            case .candle: return [0.9, 0.75, 0.95, 0.8, 0.9, 0.7, 0.85]
            case .shuffle: return [1, 0.5, 0.8, 0.35, 0.9, 0.6, 1]
            case .festive: return [1, 0.15, 1, 0.15, 1, 0.15, 1]
            }
        }()
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                Circle().fill(Brand.glow.opacity(levels[i])).frame(width: 6, height: 6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Схема экрана: где будет гирлянда.
struct EdgesSchematic: View {
    let edges: Edges
    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            ctx.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(.secondary), lineWidth: 1)
            let c = Color.secondary          // нейтрально: в окне один акцентный цвет
            let t: CGFloat = 4
            if edges.top { ctx.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: t)), with: .color(c)) }
            if edges.bottom { ctx.fill(Path(CGRect(x: r.minX, y: r.maxY - t, width: r.width, height: t)), with: .color(c)) }
            ctx.fill(Path(CGRect(x: r.minX, y: r.minY, width: t, height: r.height)), with: .color(c))
            ctx.fill(Path(CGRect(x: r.maxX - t, y: r.minY, width: t, height: r.height)), with: .color(c))
        }
        .accessibilityHidden(true)
    }
}

/// Подсказка с клавишами в плашках.
struct KeyHint: View {
    let text: String
    let keys: [String]
    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize()
            ForEach(keys, id: \.self) { k in
                Text(k).font(.caption.monospaced()).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.2)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text): Control Option Command \(keys.last ?? "")")
    }
}

enum LoginItem {
    static var isEnabled: Bool {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }
    static func set(_ on: Bool) -> String? {
        guard #available(macOS 13.0, *) else { return "macOS 13+" }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if on && SMAppService.mainApp.status == .requiresApproval {
                return Loc.english ? "Allow it in System Settings → General → Login Items" : "Разрешите в Системных настройках → Основные → Объекты входа"
            }
            return nil
        } catch {
            return (Loc.english ? "Failed: " : "Не получилось: ") + error.localizedDescription
        }
    }
}

// MARK: - Значки

enum Icons {
    static func statusIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let wire = NSBezierPath()
            wire.move(to: NSPoint(x: 1, y: 14))
            wire.curve(to: NSPoint(x: 17, y: 14), controlPoint1: NSPoint(x: 6, y: 10), controlPoint2: NSPoint(x: 12, y: 10))
            wire.lineWidth = 1.3
            wire.stroke()
            NSBezierPath(ovalIn: NSRect(x: 5.5, y: 2, width: 7, height: 8.5)).fill()
            NSBezierPath(rect: NSRect(x: 7.3, y: 9.5, width: 3.4, height: 2.6)).fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Glowrim"
        return img
    }

    static func appIcon(size: CGFloat) -> NSImage {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let i = NSImage(contentsOf: url) {
            i.size = NSSize(width: size, height: size)
            return i
        }
        return NSImage(size: NSSize(width: size, height: size))
    }

    private static var corners: [String: NSImage] = [:]
    /// Превью угла 16:9 (360×202) для окна и приветствия — `tools/make_corner_thumbs.py`.
    static func corner(_ model: String) -> NSImage {
        if let i = corners[model] { return i }
        if let url = Bundle.main.url(forResource: "corner-\(model)", withExtension: "jpg"), let i = NSImage(contentsOf: url) { corners[model] = i; return i }
        return thumb(model)
    }
    /// Превью 54×18 pt для подменю «Вид».
    static func menuPreview(_ model: String) -> NSImage {
        let src = thumb(model)
        let img = NSImage(size: NSSize(width: 54, height: 18), flipped: false) { r in
            let p = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3); p.addClip()
            src.draw(in: r, from: NSRect(x: 0, y: src.size.height * 0.45, width: src.size.width, height: src.size.height * 0.55),
                     operation: .copy, fraction: 1)
            return true
        }
        return img
    }

    private static var thumbs: [String: NSImage] = [:]
    static func thumb(_ model: String) -> NSImage {
        if let i = thumbs[model] { return i }      // без чтения с диска на каждую перерисовку окна
        if let url = Bundle.main.url(forResource: "thumb-\(model)", withExtension: "jpg"), let i = NSImage(contentsOf: url) { thumbs[model] = i; return i }
        return NSImage(size: NSSize(width: 200, height: 60))
    }
}

// MARK: - Быстрое меню (значок в строке меню и правый клик по значку в Dock)
//
// Разбор командой 24.12, п. 6: первая строка — состояние с выключателем (из GarlandStatus, как и окно), дальше
// главное действие, затем «спрятать на время» с часами окончания, вид и мигание в подменю, настройки, о программе, выход.

/// Строка состояния меню: «Гирлянда горит» / «Спрятана до 16:30» + выключатель, как у Wi-Fi и Bluetooth.
final class StatusRowView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let sw = NSSwitch()
    var onToggle: ((Bool) -> Void)?

    init(width: CGFloat = 270) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        label.font = .menuFont(ofSize: 0).withWeight(.semibold)
        label.translatesAutoresizingMaskIntoConstraints = false
        sw.controlSize = .small
        sw.translatesAutoresizingMaskIntoConstraints = false
        sw.target = self
        sw.action = #selector(flip)
        addSubview(label); addSubview(sw)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            sw.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            sw.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: sw.leadingAnchor, constant: -10),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(text: String, on: Bool) {
        label.stringValue = text
        sw.state = on ? .on : .off
        sw.setAccessibilityLabel(text)
    }
    @objc private func flip() { onToggle?(sw.state == .on) }
}

private extension NSFont {
    func withWeight(_ w: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: pointSize, weight: w)
    }
}

final class MenuBuilder: NSObject, NSMenuDelegate {
    let settings: Settings
    let models: [ModelInfo]
    let openSettings: () -> Void
    /// Меню значка открылось — убрать подсказку первого запуска.
    var onMenuOpen: (() -> Void)?

    init(settings: Settings, models: [ModelInfo], openSettings: @escaping () -> Void) {
        self.settings = settings
        self.models = models
        self.openSettings = openSettings
    }

    func quickMenu(includeQuit: Bool) -> NSMenu {
        let m = NSMenu(title: "Glowrim")
        fill(m, includeQuit: includeQuit)
        return m
    }

    private func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    /// Ближайшие 9:00 («до утра»): ночью — сегодня, днем — завтра.
    static func nextMorning(from now: Date = Date()) -> Date {
        let cal = Calendar.current
        let today9 = cal.date(bySettingHour: 9, minute: 0, second: 0, of: now) ?? now
        return today9 > now ? today9 : (cal.date(byAdding: .day, value: 1, to: today9) ?? today9)
    }

    /// Текст строки состояния — из того же GarlandStatus, что и выключатель окна.
    var statusText: String {
        let st = GarlandStatus.shared
        if !settings.enabled { return L("Гирлянда выключена") }
        if let r = st.reasonText { return r }
        return L("Гирлянда горит")
    }

    func fill(_ menu: NSMenu, includeQuit: Bool = true) {
        menu.removeAllItems()
        let st = GarlandStatus.shared
        // 1. Состояние с выключателем
        let row = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        let rv = StatusRowView()
        rv.update(text: statusText, on: st.visible)
        rv.onToggle = { [weak self, weak menu] on in
            guard let self else { return }
            if on { self.settings.hiddenUntil = nil; self.settings.enabled = true } else { self.settings.enabled = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { rv.update(text: self.statusText, on: GarlandStatus.shared.visible) }
            _ = menu
        }
        row.view = rv
        menu.addItem(row)
        menu.addItem(.separator())
        // 2. Главное действие и «спрятать на время» с часами окончания
        let hidden = !settings.enabled || (settings.hiddenUntil.map { $0 > Date() } ?? false)
        let on = item(hidden ? L("Показать гирлянду") : L("Спрятать гирлянду"), #selector(toggleEnabled), key: "g")
        on.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(on)
        let hourEnd = Date().addingTimeInterval(3600)
        menu.addItem(item("\(L("Спрятать на 1 час")) (\(L("до")) \(time(hourEnd)))", #selector(hideHour)))
        menu.addItem(item("\(L("Спрятать до утра")) (\(L("до")) \(time(MenuBuilder.nextMorning())))", #selector(hideMorning)))
        let calmOn = settings.calmUntil.map { $0 > Date() } ?? false
        let calm = item(calmOn ? "\(L("Потише на час")) (\(L("до")) \(time(settings.calmUntil!)))" : L("Потише на час"), #selector(calmHour))
        calm.state = calmOn ? .on : .off
        menu.addItem(calm)
        menu.addItem(.separator())
        // 3. Вид и мигание в подменю, текущий выбор в заголовке, у вида — превью
        let cur = models.first { $0.id == settings.model }.map { L($0.title) } ?? ""
        let gItem = NSMenuItem(title: "\(L("Вид")) › \(cur)", action: nil, keyEquivalent: "")
        let gSub = NSMenu(title: L("Вид"))
        for (i, m) in models.enumerated() {
            let it = item(L(m.title), #selector(pickModel(_:)))
            if settings.isLocked(model: m.id) { it.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: Store.price) }
            else { it.image = Icons.menuPreview(m.id) }
            it.tag = i
            it.state = m.id == settings.model ? .on : .off
            gSub.addItem(it)
        }
        gItem.submenu = gSub
        menu.addItem(gItem)
        let mItem = NSMenuItem(title: "\(L("Мигание")) › \(settings.mode.title)", action: nil, keyEquivalent: "")
        let mSub = NSMenu(title: L("Мигание"))
        for m in BlinkMode.ordered {
            let it = item(m.title, #selector(pickMode(_:)))
            if settings.isLocked(mode: m) { it.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: Store.price) }
            it.tag = m.rawValue
            it.state = m == settings.mode ? .on : .off
            mSub.addItem(it)
        }
        mItem.submenu = mSub
        menu.addItem(mItem)
        menu.addItem(.separator())
        // 4. Настройки, о программе, выход
        let pref = item(L("Настройки…"), #selector(showSettings), key: ",")
        pref.keyEquivalentModifierMask = [.command]
        menu.addItem(pref)
        menu.addItem(item(L("О программе Glowrim"), #selector(showAbout)))
        if includeQuit {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: L("Выйти из Glowrim"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        }
    }

    /// Меню значка в строке меню — с выходом; меню «Гирлянда» в строке меню приложения — без (выход в меню Glowrim).
    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu, includeQuit: menu.title == "Status") }
    func menuWillOpen(_ menu: NSMenu) { if menu.title == "Status" { onMenuOpen?() } }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc func showSettings() { GarlandStatus.shared.settingsTab = .garland; openSettings() }
    @objc func showAbout() { GarlandStatus.shared.settingsTab = .about; openSettings() }
    @objc func toggleEnabled() {
        if let u = settings.hiddenUntil, u > Date() { settings.hiddenUntil = nil; settings.enabled = true; return }
        settings.enabled.toggle()
    }
    /// Повторный выбор отменяет «потише» досрочно.
    @objc func calmHour() {
        if let c = settings.calmUntil, c > Date() { settings.calmUntil = nil } else { settings.calmUntil = Date().addingTimeInterval(3600) }
    }
    @objc func hideHour() { settings.hiddenUntil = Date().addingTimeInterval(3600) }
    @objc func hideMorning() { settings.hiddenUntil = MenuBuilder.nextMorning() }
    @objc func pickModel(_ s: NSMenuItem) {
        let id = models[s.tag].id
        if settings.isLocked(model: id) { openSettings() } else { settings.model = id }
    }
    @objc func pickMode(_ s: NSMenuItem) {
        let m = BlinkMode(rawValue: s.tag)!
        if settings.isLocked(mode: m) { openSettings() } else { settings.mode = m }
    }
}

// MARK: - Платная версия (заготовка): замок с ценой и экран «Все гирлянды»

struct LockBadge: View {
    var small = false
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "lock.fill")
            Text(Store.price)
        }
        .font(small ? .caption2.weight(.semibold) : .caption.weight(.semibold))
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .foregroundStyle(Color(red: 1, green: 0.85, blue: 0.5))
        .accessibilityLabel("\(L("Все гирлянды")): \(Store.price)")
    }
}

struct StoreView: View {
    @ObservedObject var settings: Settings
    let models: [ModelInfo]
    var onClose: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Все гирлянды")).font(.title2.weight(.semibold))
            Text(L("Все гирлянды и режимы — одна покупка навсегда.")).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(models, id: \.id) { m in
                    VStack(spacing: 4) {
                        Image(nsImage: Icons.thumb(m.id)).resizable().aspectRatio(contentMode: .fill).frame(minWidth: 0, maxWidth: .infinity).frame(height: 44).clipped().cornerRadius(6)
                        Text(L(m.title)).font(.caption)
                    }
                }
            }
            Text(BlinkMode.ordered.map(\.title).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(L("Бесплатно: одна гирлянда, «Ровный свет» и «Мерцание», все удобства.")).font(.caption)
            HStack {
                Button("\(L("Открыть все за")) \(Store.price)") { settings.isUnlocked = true; onClose() }
                    .keyboardShortcut(.defaultAction).controlSize(.large)
                Button(L("Восстановить покупку")) { settings.isUnlocked = true; onClose() }
                Spacer()
                if settings.isUnlocked { Button(L("Отладка: закрыть снова")) { settings.isUnlocked = false } }
                Button(L("Закрыть")) { onClose() }.keyboardShortcut(.cancelAction)
            }
            Text(L("Оплата еще не подключена — кнопка открывает все в отладочной сборке.")).font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(22)
        .frame(width: 560)
    }
}
