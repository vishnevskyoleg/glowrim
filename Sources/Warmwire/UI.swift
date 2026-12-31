import AppKit
import SwiftUI

/// Цвета бренда Glowrim.
/// Красный — знак и главное действие; янтарь и свет — только лампы.
enum Brand {
    /// brand/red-600 oklch(0.55 0.20 26) = #CC272B
    static let accent = Color(red: 0.800, green: 0.153, blue: 0.169)
    /// Второстепенный текст. Системный .secondary на светлом фоне дает 3,9:1, здесь не меньше 4,5:1 в обеих темах.
    static let quiet = Color.primary.opacity(0.72)
    /// brand/glow oklch(0.92 0.09 80) = #FFDFA0 — огонь в схемах режимов
    static let glow = Color(red: 1.0, green: 0.875, blue: 0.627)
    /// Тот же огонь на светлом фоне: brand/glow там не виден, берем темный янтарь #B26B00.
    static func lamp(_ scheme: ColorScheme) -> Color { scheme == .dark ? glow : Color(red: 0.698, green: 0.42, blue: 0) }
}

// MARK: - Окно настроек: три вкладки, любое изменение сразу на экране, наведение — живой предпросмотр

enum SettingsTab: Int, CaseIterable, Identifiable {
    case garland = 0, behavior, about
    var id: Int { rawValue }
    var title: String { L(["Гирлянда", "Поведение", "О программе"][rawValue]) }
}

/// Живой предпросмотр карточки или режима под указателем: включается через 0,2 с неподвижного наведения, один на все плитки.
/// Порядок «ушли с одной плитки, пришли на другую» SwiftUI не обещает, поэтому уход с чужой плитки ничего не снимает.
final class HoverPreview {
    enum Target: Equatable { case model(String), mode(BlinkMode) }
    private let settings: Settings
    private var target: Target?
    private var work: DispatchWorkItem?
    static let delay = 0.2

    init(_ settings: Settings) { self.settings = settings }

    func hover(_ t: Target, inside: Bool, selected: Bool) {
        if inside && !selected {
            target = t
            schedule(after: HoverPreview.delay) { [weak self] in self?.show(t) }
        } else if inside || target == t {
            target = nil
            schedule(after: 0) { [weak self] in self?.show(nil) }
        }
    }
    /// Щелчок, другая вкладка, закрытое окно: предпросмотр снимается сразу, отложенный не сработает.
    func stop() { work?.cancel(); work = nil; target = nil; show(nil) }

    private func show(_ t: Target?) {
        if case .model(let id)? = t { settings.preview(model: id) } else { settings.preview(model: nil) }
        if case .mode(let m)? = t { settings.preview(mode: m) } else { settings.preview(mode: nil) }
    }
    private func schedule(after d: Double, _ f: @escaping () -> Void) {
        work?.cancel()
        let w = DispatchWorkItem(block: f)
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: w)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status = GarlandStatus.shared
    let hover: HoverPreview
    let models: [ModelInfo]

    /// Высота, при которой каждая вкладка видна целиком. На низком экране окно ниже, вкладка прокручивается.
    static let idealSize = NSSize(width: 660, height: 764)

    init(settings: Settings, hover: HoverPreview? = nil, models: [ModelInfo]) {
        self.settings = settings
        self.hover = hover ?? HoverPreview(settings)
        self.models = models
    }

    var body: some View {
        VStack(spacing: 0) {
            settingsHeader
            Picker("", selection: $status.settingsTab) {
                ForEach(SettingsTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .accessibilityLabel(L("Раздел настроек"))
            .padding(.bottom, 12)
            Divider()
            Group {
                switch status.settingsTab {
                case .garland: GarlandTab(settings: settings, hover: hover, models: models)
                case .behavior: BehaviorTab(settings: settings)
                case .about: AboutTab(settings: settings)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .tint(Brand.accent)
        .frame(width: SettingsView.idealSize.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: status.settingsTab) { _ in hover.stop() }
    }

    var settingsHeader: some View {
        // Keep the standard spacing for one line. Reuse the vertical margins for a second line.
        ViewThatFits(in: .horizontal) {
            header.padding(.top, 18).padding(.bottom, 12)
            header.padding(.vertical, 6)
        }
        .padding(.horizontal, 22)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: Icons.appIcon(size: 44)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppName.value).font(.title2.weight(.semibold))
                Text(L("Добавь себе новогоднего настроения")).foregroundStyle(Brand.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                // Показывает выбор человека; почему гирлянды сейчас не видно, сказано строкой ниже
                Toggle(L("Гирлянда"), isOn: Binding(
                    get: { settings.switchedOn },
                    set: { on in
                        GarlandController.viaSwitch = true
                        settings.setSwitched(on)
                    }))
                    .toggleStyle(.switch).controlSize(.large).fixedSize()
                if let r = status.note(settings) { Text(r).font(.caption).foregroundStyle(Brand.quiet).fixedSize() }
                if status.toggleKeyTaken {
                    Text(LF("Клавиши %@ заняты", settings.toggleKey.symbols)).font(.caption).foregroundStyle(.red).fixedSize()
                }
            }
        }
    }
}

/// Подпись группы: мельче и спокойнее заголовка, чтобы главное (вид и мигание) держало взгляд.
private struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.quiet).accessibilityAddTraits(.isHeader) }
}

/// Вкладка «Гирлянда»: вид, мигание, размер, яркость, скорость, края.
struct GarlandTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status = GarlandStatus.shared
    let hover: HoverPreview
    let models: [ModelInfo]

    var body: some View {
        ScrollView(.vertical) { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: L("Вид"))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(186), spacing: 27), count: 3), spacing: 8) {
                ForEach(models, id: \.id) { m in
                    let selected = settings.model == m.id
                    ModelCard(model: m, selected: selected) {
                        hover.stop(); settings.model = m.id
                    }
                    .onHover { hover.hover(.model(m.id), inside: $0, selected: selected) }
                }
            }
            HStack {
                SectionTitle(text: L("Мигание"))
                Spacer()
                CalmButton(settings: settings)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(BlinkMode.ordered) { m in
                    let selected = settings.mode == m
                    ModeTile(mode: m, selected: selected) {
                        hover.stop(); settings.mode = m
                    }
                    .onHover { hover.hover(.mode(m), inside: $0, selected: selected) }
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
                        TickSlider(value: $settings.brightness, range: Settings.brightnessRange, ticks: 3, step: nil, label: L("Яркость"))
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
                                .pickerStyle(.menu).labelsHidden().fixedSize()
                        }
                    }
                }
                GridRow {
                    HStack(spacing: 10) {
                        SectionTitle(text: L("Надпись"))
                        Picker(L("Надпись"), selection: $settings.sign) { ForEach(SignStyle.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.menu).labelsHidden().fixedSize()
                    }
                    if status.hasNotch {
                        Toggle(L("Огни по контуру выреза камеры"), isOn: $settings.notchLights).toggleStyle(.checkbox)
                    } else if signHidden {
                        signNote
                    }
                }
                if status.hasNotch && signHidden { signNote }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .frame(width: 660, alignment: .leading)
    }

    private var signHidden: Bool { settings.sign != .none && !settings.edges.top }
    private var signNote: some View {
        Text(L("Надпись видна, когда гирлянда есть сверху")).font(.caption).foregroundStyle(Brand.quiet)
    }
}

/// «Потише на час»: кнопка-переключатель с временем окончания; повторный щелчок отменяет. То же имя, что в меню.
struct CalmButton: View {
    @ObservedObject var settings: Settings
    var body: some View {
        let on = settings.calmUntil.map { $0 > Date() } ?? false
        Toggle(isOn: Binding(get: { on }, set: { settings.calmUntil = $0 ? Date().addingTimeInterval(3600) : nil })) {
            if on, let c = settings.calmUntil {
                Text("\(L("Потише на час")) · \(LV("до", c.formatted(date: .omitted, time: .shortened)))")
            } else {
                Text(L("Потише на час"))
            }
        }
        .toggleStyle(.button).controlSize(.small)
        .tint(on ? Brand.accent : Color.primary)      // красная надпись на темном фоне читается плохо
    }
}

/// Превью модели (горизонтальный отрезок гирлянды, без угла) без рамки карточки: картинка 16:9 со скруглением 9 и тонкой обводкой изображения,
/// выбор — кольцом 2 pt с зазором 2 pt и галочкой.
struct ModelCard: View {
    let model: ModelInfo
    let selected: Bool
    var compact = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(nsImage: Icons.preview(model.id)).resizable().aspectRatio(16 / 9, contentMode: .fill)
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
        .accessibilityValue(selected ? L("Выбрано") : "")      // признак «выбрано» у кнопок macOS не озвучивает
    }
}

/// Плитка режима: выбранная — мягкая подложка акцента и обводка 1,5 pt, текст основного цвета (контраст ≥ 4,5:1).
struct ModeTile: View {
    let mode: BlinkMode
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ModeIcon(mode: mode).frame(width: 64, height: 12)
                Text(mode.title).font(.callout.weight(.medium)).fixedSize()
                Text(mode.caption).font(.caption).foregroundStyle(selected ? Color.primary.opacity(0.8) : Brand.quiet).fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Brand.accent.opacity(0.22) : Color.secondary.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Brand.accent : Color.clear, lineWidth: 1.5))
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode.title), \(mode.caption)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(selected ? L("Выбрано") : "")      // признак «выбрано» у кнопок macOS не озвучивает
    }
}

/// Вкладка «Поведение»: как не мешать работе, запуск, значки, клавиши.
struct BehaviorTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status = GarlandStatus.shared
    @State private var loginOn = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section(L("Не мешать работе")) {
                Toggle(L("Прятать в полноэкранных приложениях"), isOn: $settings.autoHideFullScreen)
                Toggle(isOn: $settings.hideOnCalls) {
                    Text(L("Прятать, когда впереди Zoom, Teams или FaceTime"))
                    Text(L("Звонки в браузере не распознаются")).foregroundStyle(Brand.quiet)
                }
                Toggle(isOn: $settings.calmWhileTyping) {
                    Text(L("Потише, пока печатаю"))
                    Text(L("Через 3 секунды набора включается «Дыхание», после паузы в 10 секунд возвращается ваш режим")).foregroundStyle(Brand.quiet)
                }
            }
            Section(L("Запуск и значки")) {
                Toggle(L("Запускать при входе в систему"), isOn: Binding(get: { loginOn }, set: { on in
                    loginError = LoginItem.set(on)
                    loginOn = LoginItem.isEnabled
                }))
                if let e = loginError { Text(e).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                Toggle(L("Значок в строке меню"), isOn: $settings.menuBarIcon)
                Toggle(isOn: Binding(get: { settings.dockIcon || !settings.menuBarIcon }, set: { settings.dockIcon = $0 })) {
                    Text(L("Значок в Dock"))
                    if let c = dockCaption { Text(c).foregroundStyle(Brand.quiet) }
                }
                .disabled(!settings.menuBarIcon)
            }
            Section {
                keyPicker(L("Спрятать и показать"), $settings.toggleKey, KeyCombo.toggleChoices, taken: status.toggleKeyTaken)
                keyPicker(L("Открыть настройки"), $settings.settingsKey, KeyCombo.settingsChoices, taken: status.settingsKeyTaken)
            } header: {
                Text(L("Клавиши"))
            } footer: {
                Text(L("Не срабатывают? Сочетание могла занять другая программа, выберите другое."))
                    .font(.caption).foregroundStyle(Brand.quiet).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        // запуск при входе могли переключить в Системных настройках, пока окно открыто
        .onAppear { loginOn = LoginItem.isEnabled }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginOn = LoginItem.isEnabled
            if loginOn { loginError = nil }
        }
    }

    private var dockCaption: String? {
        if !settings.menuBarIcon { return L("Виден всегда, пока нет значка в строке меню") }
        if settings.dockIcon { return nil }
        return status.menuIconVisible ? L("Сейчас виден, только пока открыто это окно") : L("Виден и так: значок в строке меню не поместился")
    }

    private func keyPicker(_ title: String, _ value: Binding<KeyCombo>, _ choices: [KeyCombo], taken: Bool) -> some View {
        Picker(selection: value) {
            ForEach(choices) { Text($0.title).tag($0).accessibilityLabel($0.spoken) }
        } label: {
            Text(title)
            if taken { Text(L("Это сочетание занято в macOS, выберите другое")).foregroundStyle(.red) }
        }
        .accessibilityValue(value.wrappedValue.spoken)
    }
}

/// Вкладка «О программе»: версия, обновления, сайт, код, автор, поддержка, сброс с подтверждением.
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
                        Text(LV("Версия", AppName.version)).foregroundStyle(Brand.quiet)
                        Text(L("Бесплатно, исходный код открыт для просмотра. Без разрешений и без аналитики.")).font(.caption).foregroundStyle(Brand.quiet)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                LabeledContent(L("Обновления")) {
                    Button(L("Проверить обновления…")) { Links.Handler.shared.checkUpdates() }.tint(.primary)
                }
                LabeledContent(L("Сайт")) {
                    Button(Links.siteTitle) { Links.Handler.shared.website() }.buttonStyle(.link)
                }
                LabeledContent(L("Исходный код")) {
                    Button("github.com/\(Links.owner)/\(Links.repoName)") { Links.Handler.shared.source() }
                        .buttonStyle(.link)
                }
                LabeledContent(L("Автор")) {
                    Button(L("Олег Вишневский")) { Links.Handler.shared.author() }.buttonStyle(.link)
                }
                if Links.support != nil {
                    LabeledContent(L("Понравилась гирлянда?")) {
                        Button(L("Поддержать автора")) { Links.Handler.shared.support() }
                    }
                }
            }
            Section {
                LabeledContent(L("Все настройки по умолчанию")) {
                    Button(L("Сбросить настройки…")) { confirmReset = true }.tint(.primary)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(L("Сбросить все настройки Glowrim?"), isPresented: $confirmReset) {
            Button(L("Сбросить"), role: .destructive) { settings.resetToDefaults() }
            Button(L("Отмена"), role: .cancel) {}
        } message: {
            Text(L("Вид, мигание, клавиши и поведение вернутся к исходным. Запуск при входе не изменится."))
        }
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

    /// VoiceOver: «Средняя» или «85%», а не голое число.
    private var spokenValue: String {
        if let c = captions { return c[min(max(Int(value.rounded()), 0), c.count - 1)] }
        return "\(Int((value * 100).rounded()))%"
    }

    var body: some View {
        VStack(spacing: 2) {
            Group {
                if let step { Slider(value: $value, in: range, step: step) } else { Slider(value: $value, in: range) }
            }
            .accessibilityLabel(label)
            .accessibilityValue(spokenValue)
            HStack {
                ForEach(0..<ticks, id: \.self) { i in
                    if i > 0 { Spacer() }
                    Text(caption(i)).font(.caption).foregroundStyle(Brand.quiet).fixedSize()
                }
            }
            .accessibilityHidden(true)
        }
    }
}

/// Настоящее состояние гирлянды для окна и меню: видна ли и почему спрятана, какие экраны подключены, свободны ли клавиши.
final class GarlandStatus: ObservableObject {
    static let shared = GarlandStatus()
    @Published var reasonText: String?
    @Published var visible = true
    /// Есть ли среди подключенных экранов экран с вырезом: без него огни вокруг выреза предлагать незачем.
    @Published var hasNotch = false
    /// Сочетание занято macOS или она отказалась его назначить.
    @Published var toggleKeyTaken = false
    @Published var settingsKeyTaken = false
    /// Виден ли значок в строке меню: она бывает забита, и значок уходит за вырез.
    @Published var menuIconVisible = true
    /// Мигают ли схемы режимов: только пока окно настроек видно.
    @Published private(set) var schemesLive = true
    func setSchemesLive(_ on: Bool) { if schemesLive != on { schemesLive = on } }
    /// Открытая вкладка окна настроек («О программе» из меню).
    @Published var settingsTab: SettingsTab = .garland

    func refreshNotch() {
        let now = DisplayInfo.current().contains(where: \.hasNotch)
        if now != hasNotch { hasNotch = now }
    }

    /// Почему гирлянды не видно, хотя она включена. nil — видно или выключена человеком.
    func note(_ s: Settings) -> String? {
        guard s.enabled else { return nil }
        return reasonText
    }
}

/// Живая схема режима: 7 огней мигают по рисунку этого режима (обновление 8 раз в секунду, только пока окно открыто).
/// При «Уменьшить движение» — неподвижная схема.
struct ModeIcon: View {
    let mode: BlinkMode
    @ObservedObject var status = GarlandStatus.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if reduceMotion || !status.schemesLive { ModeIconStatic(mode: mode) } else { live }
    }
    private var live: some View {
        TimelineView(.periodic(from: .now, by: 0.125)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Circle().fill(Brand.lamp(scheme).opacity(ModeIcon.level(mode, i, t)))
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
    @Environment(\.colorScheme) private var scheme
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
                Circle().fill(Brand.lamp(scheme).opacity(levels[i])).frame(width: 6, height: 6)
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

// MARK: - Значки

enum Icons {
    /// Силуэт елочки из значка приложения (три яруса и звезда, как в упрощенном AppIcon-small), 18×18 pt, y вниз.
    /// Стоит в строке меню и в приветствии: один рисунок на оба места.
    static let treePath: NSBezierPath = {
        let p = NSBezierPath()
        func at(_ dx: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 9 + dx, y: y) }
        for i in 0..<10 {      // звезда
            let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5, r: CGFloat = i % 2 == 0 ? 2.8 : 1.2
            let q = at(r * cos(a), 3.3 + r * sin(a))
            if i == 0 { p.move(to: q) } else { p.line(to: q) }
        }
        p.close()
        // Ярусы: плечи, скругленные кончики, волнистый низ. Кончики подогнаны к пикселям, чтобы ступени были видны и в 1x.
        let tiers: [(top: CGFloat, neck: CGFloat, tip: CGFloat, half: CGFloat)] =
            [(5.1, 0.3, 7.35, 3.4), (7.2, 1.2, 11.35, 4.95), (11, 1.65, 15.35, 6.45)]
        for t in tiers {
            let low = t.tip + 0.4, foot = t.half - 0.65
            let c1 = t.neck + (t.half - t.neck) * 0.3, y1 = t.top + (t.tip - t.top) * 0.45
            p.move(to: at(-t.neck, t.top))
            p.curve(to: at(-t.half + 0.1, t.tip - 0.6), controlPoint1: at(-c1, y1), controlPoint2: at(-t.half + 1.05, t.tip - 1.4))
            p.curve(to: at(-foot, low), controlPoint1: at(-t.half - 0.35, t.tip - 0.15), controlPoint2: at(-t.half - 0.1, low))
            p.curve(to: at(-foot / 3, low + 0.2), controlPoint1: at(-foot * 0.87, low + 0.9), controlPoint2: at(-foot * 0.47, low + 1.1))
            p.curve(to: at(foot / 3, low + 0.2), controlPoint1: at(-foot * 0.2, low + 1.1), controlPoint2: at(foot * 0.2, low + 1.1))
            p.curve(to: at(foot, low), controlPoint1: at(foot * 0.47, low + 1.1), controlPoint2: at(foot * 0.87, low + 0.9))
            p.curve(to: at(t.half - 0.1, t.tip - 0.6), controlPoint1: at(t.half + 0.1, low), controlPoint2: at(t.half + 0.35, t.tip - 0.15))
            p.curve(to: at(t.neck, t.top), controlPoint1: at(t.half - 1.05, t.tip - 1.4), controlPoint2: at(c1, y1))
            p.close()
        }
        p.windingRule = .nonZero
        return p
    }()

    /// Шаблонный значок: система сама красит его под светлую и темную строку меню. На 2x — вектор,
    /// на 1x звезда ставится по пикселям с просветом до елки, иначе сливается с верхушкой.
    static func statusIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            if let c = NSGraphicsContext.current?.cgContext, abs(c.userSpaceToDeviceSpaceTransform.a) < 1.5 {
                for r in [(8, 0, 2, 1), (6, 1, 6, 1), (7, 2, 4, 1), (7, 3, 1, 1), (10, 3, 1, 1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                    NSRect(x: r.0, y: r.1, width: r.2, height: r.3).fill()
                }
                NSBezierPath(rect: NSRect(x: 0, y: 5, width: 18, height: 13)).addClip()
            }
            treePath.fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Glowrim"
        return img
    }

    static func appIcon(size: CGFloat) -> NSImage {
        if let url = Assets.file("AppIcon.icns"), let i = NSImage(contentsOf: url) {
            i.size = NSSize(width: size, height: size)
            return i
        }
        return NSImage(size: NSSize(width: size, height: size))
    }

    private static var previews: [String: NSImage] = [:]
    /// Превью 16:9 (360×202) для окна и приветствия: горизонтальный отрезок гирлянды крупно — `tools/make_previews.py`.
    static func preview(_ model: String) -> NSImage {
        if let i = previews[model] { return i }
        if let url = Assets.file("preview-\(model).jpg"), let i = NSImage(contentsOf: url) { previews[model] = i; return i }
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
        if let url = Assets.file("thumb-\(model).jpg"), let i = NSImage(contentsOf: url) { thumbs[model] = i; return i }
        return NSImage(size: NSSize(width: 200, height: 60))
    }
}

// MARK: - Быстрое меню (значок в строке меню и правый клик по значку в Dock)
//
// Первая строка — состояние с выключателем (из GarlandStatus, как и окно), дальше
// главное действие, затем «спрятать на время» с часами окончания, вид и мигание в подменю, настройки, о программе, выход.

/// Строка состояния меню: «Гирлянда горит» / «Спрятана до 16:30» + выключатель, как у Wi-Fi и Bluetooth.
final class StatusRowView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let sw = NSSwitch()
    var onToggle: ((Bool) -> Void)?

    init(width: CGFloat = 270) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        autoresizingMask = [.width]      // меню шире строки: выключатель остается у правого края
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
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(text: String, on: Bool) {
        label.stringValue = text
        sw.state = on ? .on : .off
        sw.setAccessibilityLabel(L("Гирлянда"))
        // длинная причина («Спрятана: полноэкранное приложение») видна целиком
        frame.size.width = max(frame.width, ceil(label.intrinsicContentSize.width + sw.intrinsicContentSize.width) + 42)
    }
    @objc private func flip() { onToggle?(sw.state == .on) }
}

private extension NSFont {
    func withWeight(_ w: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: pointSize, weight: w)
    }
}

final class MenuBuilder: NSObject, NSMenuDelegate, NSMenuItemValidation {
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
        if !settings.enabled { return L("Гирлянда выключена") }
        if let r = GarlandStatus.shared.note(settings) { return r }
        return L("Гирлянда горит")
    }

    private var toggleTitle: String { settings.switchedOn ? L("Спрятать гирлянду") : L("Показать гирлянду") }

    func fill(_ menu: NSMenu, includeQuit: Bool = true) {
        menu.removeAllItems()
        // 1. Состояние с выключателем
        let row = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        let rv = StatusRowView()
        rv.update(text: statusText, on: settings.switchedOn)
        rv.onToggle = { [weak self, weak rv, weak menu] on in
            guard let self else { return }
            self.settings.setSwitched(on)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak rv, weak menu] in
                guard let self else { return }
                rv?.update(text: self.statusText, on: self.settings.switchedOn)
                // меню еще открыто: пункт ниже называет то, что он теперь сделает
                menu?.items.first { $0.action == #selector(MenuBuilder.toggleEnabled) }?.title = self.toggleTitle
            }
        }
        row.view = rv
        menu.addItem(row)
        menu.addItem(.separator())
        // 2. Главное действие и «спрятать на время» с часами окончания
        let on = item(toggleTitle, #selector(toggleEnabled), key: settings.toggleKey.menuKey)
        on.keyEquivalentModifierMask = settings.toggleKey.menuModifiers
        menu.addItem(on)
        let hourEnd = Date().addingTimeInterval(3600)
        menu.addItem(item("\(L("Спрятать на 1 час")) (\(LV("до", time(hourEnd))))", #selector(hideHour)))
        menu.addItem(item("\(L("Спрятать до утра")) (\(LV("до", time(MenuBuilder.nextMorning()))))", #selector(hideMorning)))
        let calmOn = settings.calmUntil.map { $0 > Date() } ?? false
        let calm = item(calmOn ? "\(L("Потише на час")) (\(LV("до", time(settings.calmUntil!))))" : L("Потише на час"), #selector(calmHour))
        calm.state = calmOn ? .on : .off
        menu.addItem(calm)
        menu.addItem(.separator())
        // 3. Вид и мигание в подменю, текущий выбор в заголовке, у вида — превью
        let cur = models.first { $0.id == settings.model }.map { L($0.title) } ?? ""
        let gItem = NSMenuItem(title: "\(L("Вид")) › \(cur)", action: nil, keyEquivalent: "")
        let gSub = NSMenu(title: L("Вид"))
        for (i, m) in models.enumerated() {
            let it = item(L(m.title), #selector(pickModel(_:)))
            it.image = Icons.menuPreview(m.id)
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

    func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc func showSettings() { GarlandStatus.shared.settingsTab = .garland; openSettings() }
    @objc func showAbout() { GarlandStatus.shared.settingsTab = .about; openSettings() }
    @objc func toggleEnabled() { settings.setSwitched(!settings.switchedOn) }
    /// Прятать на время нечего, если гирлянда выключена.
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        i.action == #selector(hideHour) || i.action == #selector(hideMorning) ? settings.enabled : true
    }
    /// Повторный выбор отменяет «потише» досрочно.
    @objc func calmHour() {
        if let c = settings.calmUntil, c > Date() { settings.calmUntil = nil } else { settings.calmUntil = Date().addingTimeInterval(3600) }
    }
    @objc func hideHour() { settings.hiddenUntil = Date().addingTimeInterval(3600) }
    @objc func hideMorning() { settings.hiddenUntil = MenuBuilder.nextMorning() }
    @objc func pickModel(_ s: NSMenuItem) { settings.model = models[s.tag].id }
    @objc func pickMode(_ s: NSMenuItem) {
        if let m = BlinkMode(rawValue: s.tag) { settings.mode = m }
    }
}
