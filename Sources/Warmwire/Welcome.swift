import AppKit
import SwiftUI

// MARK: - Приветствие при первом запуске: один компактный экран, без лишних окон потом
//
// Разбор командой 24.12, п. 7: шесть видов крупными превью угла (без списка режимов: по умолчанию «Мерцание»),
// «Зажигать при входе в систему» включено прямо здесь (видно и обратимо), текст говорит, где живет приложение.
// После «Готово» — подсказка со стрелкой на значок в строке меню (AppDelegate.showMenuBarTip).

struct WelcomeView: View {
    @ObservedObject var settings: Settings
    let models: [ModelInfo]
    var onDone: (_ launchAtLogin: Bool) -> Void
    @State private var loginOn = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: Icons.appIcon(size: 52)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Гирлянда уже горит")).font(.title2.weight(.semibold))
                    Text(L("Выберите вид. Мигание и размер — потом в настройках.")).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 8) {
                ForEach(models, id: \.id) { m in
                    ModelCard(model: m, selected: settings.model == m.id, locked: false, compact: true) { settings.model = m.id }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Toggle(L("Зажигать при входе в систему"), isOn: $loginOn)
                Label {
                    Text(L("Glowrim живет в строке меню: значок с лампочкой вверху справа. Спрятать и показать — ⌃⌥⌘G."))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(nsImage: Icons.statusIcon())
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(L("Готово")) { onDone(loginOn) }.keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .tint(Brand.accent)
        .padding(22)
        .frame(width: 520)
    }
}
