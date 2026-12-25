# Changelog

All notable changes to Glowrim. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versions: [SemVer](https://semver.org/).

## [Unreleased]

### Windows 0.2.0, beta, not released yet

Glowrim for Windows has its own version numbers. See [windows/README.md](windows/README.md).

#### Added
- The garland runs along all edges of every display, at the scale set in Windows. Betas 0.1.x had one branch in a corner.
- All six garlands and eight light modes of the Mac app, three sizes, three speeds, brightness, a choice of edges.
- One garland on all displays, with shared settings. A new display gets it by itself.
- An optional sign: marquee letters, neon or wire.
- Hiding in full-screen apps, only on the display that is busy, and while Zoom or Teams is in front. Dimming near the pointer.
- Calmer light while you type, for an hour, or on a low battery.
- Settings window and tray menu in English and Russian. Ctrl+Alt+G hides and shows the lights, Ctrl+Alt+, opens the settings.
- Check for updates: asks GitHub only after a click and sends only the version of Glowrim.
- Start at sign-in, off until you turn it on.
- An installer for the current user, without administrator rights. The ZIP without installation stays.

#### Known limits
- No digital signature, so SmartScreen may warn you.
- Tested on Windows Server in GitHub Actions, not on an ordinary Windows 11 PC yet.

<details>
<summary>По-русски</summary>

- Гирлянда идет по всему краю каждого экрана и учитывает масштаб Windows. В 0.1.x была одна ветка в углу.
- Шесть гирлянд и восемь режимов света, как на Mac, три размера и три скорости.
- Гирлянда горит на всех экранах сразу, настройки общие, новый экран получает ее сам. Надпись: буквы-лампочки, неон или проволока.
- Прячется в полноэкранных программах только на занятом экране и пока впереди Zoom или Teams. Тускнеет рядом с курсором.
- Свет спокойнее, пока вы печатаете, на час или при низком заряде.
- Окно настроек и меню у часов на русском и английском. Ctrl+Alt+G прячет и показывает гирлянду, Ctrl+Alt+запятая открывает настройки.
- «Проверить обновления»: запрос к GitHub только по нажатию, уходит только номер версии Glowrim.
- Автозапуск сначала выключен.
- Установщик без прав администратора, ZIP без установки остается.
- Цифровой подписи нет, SmartScreen может показать предупреждение. На обычном ПК с Windows 11 еще не проверяли.
</details>

## [1.0.1] - 2026-12-25

### Changed
- From this version the code is under PolyForm Noncommercial 1.0.0 instead of MIT. The app stays free. Commercial use needs written permission. The code of version 1.0 stays under MIT.
- Garland previews in Settings and on the welcome screen are larger and show a straight stretch of the garland, without the corner.
- The menu bar icon is a Christmas tree silhouette instead of a bulb. The welcome screen shows the same icon.
- About: Source code leads to this repository instead of "Coming to GitHub".
- About: Website leads to this repository until the Glowrim page is ready.
- If Check for Updates fails, the button opens the latest release on GitHub.

### Added
- About: the author, with a link.
- License files inside the app, in `Contents/Resources/Licenses`.

### Fixed
- The garland hides in full-screen apps on MacBooks with a camera notch, on the second display and in Split View.
- Closing the welcome window with the red button no longer leaves the icon in the Dock.
- If launch at login cannot be turned on, for example from the disk image, the app says so.
- The lights are not calculated while the garland is hidden or the display sleeps.
- Check for Updates no longer sends the language of your Mac.
- ⌃⌥⌘R is no longer taken by the app.
- The README no longer says the garlands are built from photos; the branches are AI-generated.

### Removed
- `assets-src`, the source images: the repository is over 200 MB lighter without them, and the app builds from the ready sprites.
- Homebrew instructions in the README: the tap is not available.
- About: Support the Author is hidden until its page is ready.

<details>
<summary>По-русски</summary>

- С этой версии код под лицензией PolyForm Noncommercial 1.0.0 вместо MIT. Приложение остается бесплатным, для коммерческого использования нужно письменное разрешение. Код 1.0 остается под MIT.
- Гирлянда прячется в полноэкранных приложениях на MacBook с вырезом, на втором мониторе и в Split View.
- Если закрыть приветствие красной кнопкой, значок больше не остается в Dock.
- Если запуск при входе не включился, например из образа диска, приложение об этом скажет.
- Огни не рассчитываются, пока гирлянда спрятана или экран погашен.
- Проверка обновлений больше не передает язык Mac, сочетание ⌃⌥⌘R освобождено.
- Исходные картинки `assets-src` убраны из репозитория: он легче больше чем на 200 МБ, сборка идет без них.
- Файлы лицензий лежат внутри приложения.
- Из README убраны слова о гирляндах из фотографий (ветки созданы с помощью ИИ) и установка через Homebrew.
- Превью гирлянд в настройках и приветствии крупнее: прямой отрезок гирлянды без угла.
- В строке меню силуэт елочки вместо лампочки. Тот же значок стоит в приветствии.
- «О программе»: добавлена строка «Автор» со ссылкой.
- «Исходный код» и «Сайт» ведут на GitHub. «Сайт» вернется на свою страницу, когда она откроется.
- «Поддержать автора» скрыта, пока страницы нет.
- Если проверка обновлений не удалась, кнопка открывает последний выпуск на GitHub.

</details>

## [1.0] - 2026-12-24

First public release.

### Added
- 6 photorealistic garlands: Fir, Cedar & Eucalyptus, Spruce in Copper Dew, Snowy Spruce with Silver, White Snow, Spruce & Cluster.
- 8 light modes, calm to bright: Twinkle (default), Steady, Candle, Breathe, Wave, Sparks, Chase, Festive (six programs in a loop, softens by itself after 10 minutes).
- The glow the bulbs cast on the screen dims and brightens with the bulbs.
- Reduce Motion: the lights stay steady, and the setting is picked up without a restart.
- Slim, Medium and Lush sizes, three speeds, brightness.
- Garland on every display, with corners; stops above the Dock.
- Click-through: the garland never takes clicks, and turns translucent under the pointer.
- Hides in full-screen apps and while Zoom, Teams or FaceTime is in front.
- Energy saver on battery and in Low Power Mode.
- ⌃⌥⌘G to hide, ⌃⌥⌘, for settings.
- Menu bar menu with a status row and switch, Hide for 1 hour, Hide until morning, Calmer for an hour, garland and pattern submenus.
- Settings in three tabs: Lights, Behavior, About (Check for Updates, website, source code, support, reset with confirmation).
- Optional lights around the camera notch.
- Welcome screen on first launch: six garlands to pick from, Light up at login on by default, a pointer to the menu bar icon.
- English and Russian interface.
- Universal app (Apple silicon and Intel), macOS 13 or later.

[Unreleased]: https://github.com/vishnevskyoleg/glowrim/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/vishnevskyoleg/glowrim/compare/v1.0...v1.0.1
[1.0]: https://github.com/vishnevskyoleg/glowrim/releases/tag/v1.0
