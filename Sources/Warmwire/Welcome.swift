import AppKit
import SwiftUI

// MARK: - Приветствие при первом запуске: один компактный экран, без лишних окон потом
//
// Шесть видов крупными превью (горизонтальный отрезок гирлянды, без списка режимов: по умолчанию «Мерцание»),
// «Зажигать при входе в систему» включено прямо здесь (видно и обратимо), текст говорит, где живет приложение.
// После «Готово» — подсказка со стрелкой на значок в строке меню (AppDelegate.showMenuBarTip).

struct WelcomeView: View {
    @ObservedObject var settings: Settings
    let models: [ModelInfo]
    var onDone: (_ launchAtLogin: Bool) -> Void
    /// Программа открыта из образа или «Загрузок»: запуск при входе отсюда не включить, говорим об этом сразу.
    var refusal: String? = LoginItem.refusal(.current)
    @State private var loginOn = true

    /// Сочетание называем, только если оно работает.
    private var hint: String {
        let place = L("Glowrim живет в строке меню: значок с елочкой вверху справа.")
        guard settings.toggleKey != .off, !GarlandStatus.shared.toggleKeyTaken else { return place }
        return place + "\n" + LF("Спрятать и показать: %@.", settings.toggleKey.symbols)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: Icons.appIcon(size: 52)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Гирлянда уже горит")).font(.title2.weight(.semibold))
                    Text(L("Выберите вид. Мигание и размер меняются в настройках.")).foregroundStyle(Brand.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 8) {
                ForEach(models, id: \.id) { m in
                    ModelCard(model: m, selected: settings.model == m.id, compact: true) { settings.model = m.id }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Toggle(L("Зажигать при входе в систему"), isOn: Binding(get: { loginOn && refusal == nil }, set: { loginOn = $0 }))
                    .disabled(refusal != nil)
                if let r = refusal { Text(r).font(.callout).foregroundStyle(Brand.quiet).fixedSize(horizontal: false, vertical: true) }
                Label {
                    Text(hint)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(nsImage: Icons.statusIcon())
                }
                .font(.callout).foregroundStyle(Brand.quiet)
            }
            HStack {
                Spacer()
                Button(L("Готово")) { onDone(loginOn && refusal == nil) }.keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .tint(Brand.accent)
        .padding(22)
        .frame(width: 520)
    }
}
