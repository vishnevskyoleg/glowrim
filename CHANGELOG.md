# Changelog

All notable changes to Glowrim. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versions: [SemVer](https://semver.org/).

## 1.2.1 - Unreleased

### Mac
- The caption under Glowrim in Settings now reads “Add some Christmas spirit to your desktop”. With larger text, the caption wraps so the status and switch stay visible.

<details>
<summary>По-русски</summary>

- Под названием Glowrim в настройках теперь написано «Добавь себе новогоднего настроения». При крупном шрифте подпись переносится на вторую строку, а статус и переключатель остаются видны.

</details>

## [1.2.0] and [Windows 0.3.0] - 2026-12-28

### Added
- Ten more languages on Mac and Windows: Kazakh, German, Spanish, French, Italian, Polish, Brazilian Portuguese, Japanese, Simplified and Traditional Chinese. Glowrim follows the language of the system and shows English if it does not have it. On Mac you can set the language only for Glowrim in System Settings › General › Language & Region › Applications, on Windows in Settings › Behavior. The translations were made and checked by machine: if something sounds wrong in your language, open an issue.

### Fixed
- On Windows a screen reader says the name of the snow level list in Settings › Lights.

<details>
<summary>По-русски</summary>

- Еще десять языков на Mac и Windows: казахский, немецкий, испанский, французский, итальянский, польский, португальский (Бразилия), японский, китайский упрощенный и традиционный. Glowrim берет язык системы, а если его нет, показывает английский. Язык только для Glowrim на Mac выбирается в «Системных настройках» › «Основные» › «Язык и регион» › «Приложения», на Windows в настройках программы, «Поведение». Переводы сделаны и проверены машиной: если что-то звучит неправильно, напишите нам.
- На Windows экранный диктор называет список уровней снега в «Настройки › Гирлянда».

</details>

## [Windows 0.2.1] - 2026-12-28

Only for Windows. The Mac version stays 1.1.0.

### Added
- Falling snow: light, moderate or heavy. Light snow is on at first, also after an update. The switch is in Settings › Lights. It moves up to 30 times a second, slower if the computer is busy, and 10 times a second on battery.
- Settings tell you when Windows did not save your choice.
- Glowrim says so if its window did not open, or if a copy that is already running does not answer.
- Ctrl+Tab and Ctrl+Page Up or Page Down switch the tabs in Settings.
- The garland also hides while the current Webex app is in front.

### Changed
- The welcome window offers start at sign-in with the box ticked. Nothing is set until you click Done. In a temporary folder the box is gray and a line says why.
- Check for updates tells apart no internet, a GitHub limit and an unclear answer. With a limit it says when to try again, if GitHub gave the time.
- Hide for 1 hour and Hide until morning are gray in the tray menu while the garland is off.
- Settings explain when Calmer while I type switches the light and when your pattern returns. The reset says that it also changes shortcuts and language.
- The tray icon and menu match the scale of the display with the taskbar.

### Fixed
- A read-only settings file no longer blocks saving.
- An error in one part no longer closes the whole app.
- The low battery question goes away when you plug in the charger.
- Choosing a garland or a pattern in the tray menu no longer lights a hidden garland.

### Known limits
- No digital signature, so SmartScreen may warn you.
- In Settings › Lights a screen reader does not say the name of the snow level list.
- What is tested and what is not: [windows/README.md](windows/README.md#tested).

<details>
<summary>По-русски</summary>

- Падает снег: слабый, умеренный или сильный. Сначала включен слабый, в том числе после обновления. Переключатель в «Настройки › Гирлянда». Обновляется до 30 раз в секунду, на занятом компьютере реже, на батарее 10.
- Настройки сообщают, если Windows не сохранила выбор. Пометка «Только чтение» на файле настроек больше не мешает.
- Glowrim пишет, если его окно не открылось или уже запущенная копия не отвечает.
- Ctrl+Tab и Ctrl+Page Up или Page Down переключают вкладки настроек.
- Гирлянда прячется и тогда, когда впереди новый Webex.
- В приветствии сразу стоит галочка запуска при входе. Включается он только после «Готово». Из временной папки галочка серая, рядом написано почему.
- «Проверить обновления» различает, что случилось: нет интернета, GitHub ограничил число проверок или ответ непонятен. При ограничении пишет, когда повторить, если GitHub назвал время.
- Пока гирлянда выключена, пункты «Спрятать на 1 час» и «Спрятать до утра» в меню у часов серые.
- В настройках написано, когда «Потише, пока печатаю» меняет свет и когда возвращается ваш режим. Сброс предупреждает, что вернет и клавиши с языком.
- Значок у часов и меню держат масштаб того монитора, где панель задач.
- Ошибка в одной части больше не закрывает всю программу.
- Вопрос о низком заряде уходит, когда подключили зарядку.
- Выбор вида или мигания в меню у часов больше не зажигает спрятанную гирлянду.
- В «Настройки › Гирлянда» экранный диктор не называет список уровней снега.
- Цифровой подписи нет, SmartScreen может показать предупреждение. Что проверено и что нет: [windows/README.md](windows/README.md#проверено).
</details>

## [1.1.0] - 2026-12-26

### Added
- One garland on every display. Garland, lights, speed, brightness, size, edges, background and sign are shared: change a setting once and it changes on all displays. A monitor you connect gets the garland by itself.
- The sign, if you turn it on, is on every display with a top edge.
- Another set of shortcuts in Settings › Behavior, in case an app already uses ⌃⌥⌘G or ⌃⌥⌘,.
- Launch at login comes back after an update and works from an external drive.

### Changed
- Branches join without visible seams or repeats, and corners next to the Dock are clean.
- Size is counted from the short side of the display, so a portrait display gets a thinner garland.
- All displays blink in step. Festive stays within three flashes per second at any speed.
- With Reduce Motion on, the lights are completely still.
- The settings window scrolls on small screens and stays where you moved it.
- The main switch shows your choice, and a line below says why the garland is hidden.
- The sign and the camera notch lights are now in Settings › Lights.
- Displays of the same size share one set of images, so extra displays need less memory.
- Energy saver also turns on when the Mac is very hot.

### Fixed
- No more dark spots under the branches on light wallpapers.
- Connecting a display or opening an app no longer redraws the garland on the other displays and does not reset the lights.
- The garland hides for borderless games, video and slide shows, also on the display you are not working on, and no longer flashes over a full-screen video there.
- A maximized window is no longer mistaken for full screen when displays share a Space or the menu bar hides itself.
- The lights are no longer dark after you turn the garland off in Settings and on with the keyboard.
- Nothing runs while the Mac is locked or another user is active.
- Breathe has no seam in the top left corner. Lights around the camera notch follow its rounded shape.
- Opening a new version replaces the old one that is still running. Of two copies opened together, one stays.
- Check for Updates tells apart no internet, a GitHub limit and an unclear answer.
- The gap for the Dock is the right width from the start, so the garland no longer shifts the first time you connect a display or open an app.
- Moving Glowrim to another folder while it is running no longer crashes it.
- Garland corners stay see-through while the pointer rests on them.
- Changes from the menu and sliders show at once, without closing the menu or letting go.
- A preview no longer stays on screen after you minimize Settings or switch apps.
- Closed Settings no longer use the processor for pattern previews.
- The Dock icon stays while the welcome window or minimized Settings are open.
- On a Russian Mac, system menu items and VoiceOver roles are in Russian too.

<details>
<summary>По-русски</summary>

- Одна гирлянда на всех мониторах. Модель, режим, скорость, яркость, толщина, края, фон и надпись общие: меняете один раз, меняется везде. Новый монитор получает гирлянду сам.
- Надпись, если она включена, стоит на каждом мониторе, где виден верхний край.
- В «Поведении» можно выбрать другой набор клавиш, если ⌃⌥⌘G или ⌃⌥⌘, заняты.
- Запуск при входе восстанавливается после обновления и работает с внешнего диска.
- Ветки соединяются без видимых стыков и повторов, углы рядом с Dock аккуратные.
- Толщина считается от короткой стороны экрана: на вертикальном мониторе гирлянда тоньше.
- Огни на всех мониторах идут в такт. «Новогодняя» дает не больше трех вспышек в секунду на любой скорости.
- При «Уменьшить движение» огни неподвижны.
- Окно настроек прокручивается на небольшом экране и остается там, куда его передвинули.
- Выключатель показывает ваш выбор, а строка ниже говорит, почему гирлянда спряталась.
- «Надпись» и огни вокруг выреза теперь на вкладке «Гирлянда».
- Экраны одного размера делят один набор картинок: дополнительные мониторы занимают меньше памяти.
- Экономный режим включается и при сильном нагреве Mac.
- На светлых обоях нет темных пятен под ветками.
- Подключение монитора и запуск программ не перерисовывают гирлянду на остальных экранах и не сбивают огни.
- Гирлянда прячется за играми, видео и презентациями без рамок, в том числе на соседнем мониторе, и не мигает там поверх фильма.
- Развернутое окно не считается полным экраном при общем Space или скрытой строке меню.
- Огни не остаются темными, если выключить гирлянду в настройках и включить клавишами.
- Пока Mac заблокирован или за ним другой пользователь, гирлянда не тратит ресурсы.
- В «Дыхании» нет шва в левом верхнем углу, огни у выреза повторяют его скругление.
- Новая версия сменяет работающую старую. Из двух копий, открытых разом, остается одна.
- Проверка обновлений различает: нет сети, лимит GitHub, непонятный ответ.
- Место под Dock сразу нужной ширины: гирлянда не сдвигается, когда вы впервые подключаете монитор или открываете программу.
- Glowrim больше не падает, если перенести ее в другую папку во время работы.
- Угол гирлянды остается прозрачным, пока на нем стоит указатель.
- Изменения из меню и ползунков видны сразу, меню закрывать не нужно.
- Предпросмотр не остается на экране, если свернуть настройки или перейти в другую программу.
- Закрытые настройки не тратят процессор на схемы режимов.
- Значок в Dock не пропадает, пока открыто приветствие или свернуты настройки.
- На русском Mac системные пункты меню и подписи VoiceOver тоже русские.

</details>

### Windows 0.2.0

Glowrim for Windows has its own version numbers. See [windows/README.md](windows/README.md).

#### Added
- The garland runs along all edges of every display, at the scale set in Windows. Versions 0.1.x had one branch in a corner.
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
- Tested on Windows Server in GitHub Actions.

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
- Цифровой подписи нет, SmartScreen может показать предупреждение.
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

[1.2.0]: https://github.com/vishnevskyoleg/glowrim/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/vishnevskyoleg/glowrim/compare/v1.0.1...mac-next
[1.0.1]: https://github.com/vishnevskyoleg/glowrim/compare/v1.0...v1.0.1
[1.0]: https://github.com/vishnevskyoleg/glowrim/releases/tag/v1.0
