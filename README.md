<p align="center">
  <img src="docs/images/cover.jpg" alt="GLOWRIM in big red letters, a snowman with a red bucket on his head behind them" width="900">
</p>

<h1 align="center">Add some Christmas spirit to your desktop</h1>

<p align="center">
  An app that hangs photoreal Christmas lights around your screen.<br>
  Clicks go straight through.<br>
  <a href="#по-русски"><b>По-русски</b></a> · <a href="https://glowrim.lovelyfriendly.com/">Website</a>
</p>

<table align="left"><tr><td align="center">
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg"><img src="docs/images/button-mac.png" alt="Download Glowrim for Mac" width="390"></a><br>
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg"><b>Glowrim.dmg, version 1.1.0</b></a><br>macOS 13+, Apple silicon and Intel
</td></tr></table>
<table align="left"><tr><td align="center">
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe"><img src="docs/images/button-windows.png" alt="Download Glowrim for Windows, beta" width="390"></a><br>
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe"><b>Glowrim-Setup.exe, beta 0.2.0</b></a><br>Windows 11, Intel and AMD 64-bit
</td></tr></table>
<br clear="both">

<p align="center">
  <b>Windows is a beta:</b> tested on one Windows 11 laptop so far. <a href="#windows">See the results</a><br>
  <b>Check before you run:</b> <a href="Sources/Warmwire">Mac code</a> · <a href="windows">Windows code</a> · checksums for <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest">Mac</a> and <a href="https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-latest">Windows</a> · build it for <a href="#build-from-source">Mac</a> or <a href="windows/README.md#build">Windows</a>
</p>

<p align="center">
  <img src="docs/images/laptop.jpg" alt="Drawing of a laptop on a desk at night with a glowing garland around its screen" width="640"><br>
  <sub>On your phone? Send yourself this page and open it on the computer.</sub>
</p>

## Your computer will try to talk you out of it

Apple has not checked this app, and the Windows version has no digital signature. So expect a warning on the first launch:

- **Mac:** click **Done**, then open **System Settings › Privacy & Security** and click **Open Anyway**. [All steps with pictures](#first-launch)
- **Windows:** click **More info**, then **Run anyway**. [Check the file first](#windows)

Go on only if you downloaded Glowrim from this page.

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/film-still.jpg">
    <img src="docs/images/film.webp" alt="Eight seconds of the Glowrim film: a snowman hangs lights on a laptop, and then the whole building lights up" width="760">
  </picture><br>
  <sub>The film and the pictures above are AI-generated. The garland on the laptop comes from the app. The snowman is not included in the download.</sub>
</p>

<p align="center">
  <a href="#what-it-is">What it does</a> ·
  <a href="#six-garlands">Garlands</a> ·
  <a href="#first-launch">First launch on Mac</a> ·
  <a href="#windows">Windows</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#faq">FAQ</a> ·
  <a href="CHANGELOG.md">What's new</a>
</p>

---

## What it is

Glowrim hangs a garland along the edges of every display: fir, spruce, cedar, snow-covered branches, with warm bulbs that glow, twinkle and chase each other. The bulbs light up the screen around them, and that glow dims and brightens with the bulbs. It sits on top of your windows, and every click, drag and scroll goes through it to the app underneath.

<p align="center">
  <img src="docs/images/settings.webp" alt="Glowrim settings: six garlands, eight light patterns, size, brightness, speed and edges" width="440"><br>
  <sub>The settings window of Glowrim 1.1.0 for Mac.</sub>
</p>

- **6 photoreal garlands.** Detailed branches and warm bulbs, not cartoon lights.
- **8 light modes, calm to bright.** Twinkle (default), Steady, Candle, Breathe, Wave, Sparks, Chase, Festive (six programs in a loop; after 10 minutes it softens by itself).
- **3 sizes and 3 speeds.** Slim, Medium, Lush; brightness slider.
- **Stays out of the way.** Clicks pass through. The garland turns translucent under the pointer, stops above the Dock, hides in full-screen apps and while Zoom, Teams or FaceTime is in front.
- **Calmer while you type.** After about 3 seconds of typing the lights switch to Breathe, and about 10 seconds after your last key press your mode comes back. On by default; the switch is in Settings › Behavior.
- **Respects Reduce Motion.** With Reduce Motion on, the lights stay steady.
- **Multiple displays.** One garland on all of them: change the style, lights or size once and every screen follows, in step. A monitor you connect gets the garland by itself.
- **Easy on the battery.** Bulbs update 15 times a second instead of 120, and on battery or in Low Power Mode the app switches to a lighter energy saver mode by itself.
- **Lives in the menu bar.** The menu shows whether the lights are on, hides them for an hour or until morning, and switches garlands. **⌃⌥⌘G** hides the garland, **⌃⌥⌘,** opens settings; you can pick other shortcuts in Settings › Behavior.
- **Optional lights around the camera notch** on MacBooks that have one.
- **English and Russian** interface.

This list describes the Mac app. The Windows beta has the same garlands and light modes; the differences are [below](#windows).

## Six garlands

<table>
  <tr>
    <td align="center"><img src="docs/images/models/01-fir.jpg" width="400" alt="Fir"><br><b>Fir</b></td>
    <td align="center"><img src="docs/images/models/02-cedar.jpg" width="400" alt="Cedar and Eucalyptus"><br><b>Cedar &amp; Eucalyptus</b></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/models/03-spruce.jpg" width="400" alt="Spruce in Copper Dew"><br><b>Spruce in Copper Dew</b></td>
    <td align="center"><img src="docs/images/models/04-snowsilver.jpg" width="400" alt="Snowy Spruce with Silver"><br><b>Snowy Spruce with Silver</b></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/models/05-whitesnow.jpg" width="400" alt="White Snow"><br><b>White Snow</b></td>
    <td align="center"><img src="docs/images/models/06-sprucecluster.jpg" width="400" alt="Spruce and Cluster"><br><b>Spruce &amp; Cluster</b></td>
  </tr>
</table>

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/demo-still.jpg">
    <img src="docs/images/demo.webp" alt="The garlands from the app, one after another, on a drawn laptop" width="640">
  </picture><br>
  <sub>The garlands are from the app, the laptop is drawn.</sub>
</p>

## Install

These steps are for Mac. On Windows 11, go to [Windows](#windows).

1. Download **[Glowrim.dmg](https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg)** (always the latest version, from [Releases](https://github.com/vishnevskyoleg/glowrim/releases/latest)).
2. Open it and drag **Glowrim** onto **Applications**.
3. Open Glowrim from Applications and follow [First launch](#first-launch).

Start it from Applications, not from the disk image or Downloads: Launch at login does not work from there.

**Update.** Click **Check for Updates** in Settings › About, download the new DMG, quit Glowrim, drag the new version onto Applications and choose Replace. Your settings stay. macOS treats every version as a new app, so you allow the first launch again.

Requirements: macOS 13 Ventura or later, Apple silicon or Intel (one universal app).

## First launch

Glowrim is signed ad hoc but **not notarized by Apple**. macOS blocks such apps on the first launch. Apple has not checked this app for malware, so allow it only if you downloaded it from this repository. The code is here to read or build yourself. You allow each version once.

1. Drag Glowrim to Applications and open it.

   <img src="docs/images/first-launch-1.png" alt="Drag Glowrim to Applications" width="480">

2. macOS says it could not verify the app. Click **Done** (not Move to Trash). On macOS 13 and 14 the button may be **Cancel** or **OK**.

   <img src="docs/images/first-launch-2.png" alt="macOS dialog: click Done" width="480">

3. Open **System Settings › Privacy &amp; Security**, scroll down to Security and click **Open Anyway**. The button shows up for about an hour after step 2.

   <img src="docs/images/first-launch-3.png" alt="Privacy and Security: Open Anyway" width="480">

4. Click **Open Anyway** again and enter your Mac password. This version now opens like any other app. After you install an update, macOS asks again.

   <img src="docs/images/first-launch-4.png" alt="Confirm with your password" width="480">

<sub>The pictures are simplified diagrams; the real windows look slightly different on each macOS version.</sub>

<details>
<summary>No Open Anyway button?</summary>

Open Glowrim from Applications once more and go back to Privacy &amp; Security. On a work Mac your administrator may have turned the button off: ask them.

If the button still does not appear, this command removes the quarantine flag from this one app, and macOS stops checking it. Use it only for a file whose checksum matches the `.sha256` on the release page:

```sh
xattr -dr com.apple.quarantine /Applications/Glowrim.app
```

Then open Glowrim again.
</details>

## Windows

Glowrim for Windows 11 is a beta. You need a 64-bit Intel or AMD processor. GitHub Actions tests it on Windows Server, and on 26 December 2026 we ran version 0.2.0 on one Windows 11 laptop with one Full HD display. Out of 64 checks:

- **48 passed.** All six garlands were drawn correctly, and all 1,000 clicks, scrolls and drags went through the garland to the window underneath.
- **7 failed,** all on frame rate: the lights ran at about 10 frames a second, and the test needs at least 12.
- **9 gave no answer.** Near the end the tester said it froze and stopped the test. We do not know the cause yet. So installing, updating and removing were not tested on that laptop. There was no second display, and the SmartScreen warning was not tested either.

1. Download **[Glowrim-Setup.exe](https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe)**. If the browser holds the file back, open its list of downloads and choose Keep.
2. Glowrim has no digital signature, so check the file before you run it. Open PowerShell from the Start menu, paste `Get-FileHash "$HOME\Downloads\Glowrim-Setup.exe"` and compare the result with the SHA-256 on the [release page](https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-latest). If the sums differ, delete the file.
3. Run it. If SmartScreen says "Windows protected your PC", choose **More info**, then **Run anyway**. Glowrim installs for your account, without an administrator password.
4. The icon appears next to the clock, sometimes under the arrow. **Ctrl+Alt+G** hides the garland.

No installation wanted? Unpack **[Glowrim-Portable.zip](https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Portable.zip)** and run `Glowrim.exe`.

If Smart App Control or your antivirus blocks Glowrim, leave the protection on and skip this version.

Lights around the camera notch exist only on Mac. Updating, removing and building are in [windows/README.md](windows/README.md).

## Why no permissions

Most "decorate your Mac" apps ask for Accessibility or Screen Recording access. Glowrim asks for nothing, because it does not need to read or control anything:

- **The garland is a set of transparent windows** that ignore the mouse (`ignoresMouseEvents`). macOS delivers every click to the window underneath. No event tapping, no Accessibility.
- **It never looks at your screen.** No screenshots, no Screen Recording. To hide in full-screen apps it reads the list of open windows: which app each one belongs to, its size and position. macOS gives this to any app without a prompt.
- **It knows where the pointer is and how long ago a key was pressed.** The pointer position makes the garland translucent under it. The time since the last key press is used for **Calmer while I type**, which is on by default. Turn it off in Settings › Behavior and Glowrim stops checking that time. Glowrim does not see which keys you press.
- **Calls are detected by the app in front.** If Zoom, Teams or FaceTime is the active app, the garland hides. It does not touch the camera or microphone.
- **The Dock position** comes from the public Dock preferences, so the garland can stop above it.
- **Settings** are stored in the standard macOS preferences file in `~/Library/Preferences`.

### Privacy

- **No tracking.** No analytics, no crash reporting, no accounts. No background services besides the optional Launch at login.
- **One request, only when you click it.** Check for Updates asks GitHub for the latest release of this repository (`api.github.com/repos/vishnevskyoleg/glowrim/releases/latest`) and compares version numbers. The app sends only its own version. As with any website, GitHub also sees your IP address. The links in About just open your browser.
- Check it yourself: the source is in this repository, and a firewall such as Little Snitch or LuLu will show no connections until you click Check for Updates.

## How it compares

| | **Glowrim** | [Festivitas](https://festivitas.app) |
|---|---|---|
| What you see | Photoreal garland around the whole screen | Lights on the Dock and menu bar, falling snow |
| Permissions | None | Accessibility, for the Dock and menu bar lights |

<sub>Festivitas facts from festivitas.app, checked on 25 December 2026.</sub>

Pick Festivitas if you want lights on the Dock and menu bar and falling snow. Glowrim is for a photoreal garland framing the whole display.

## FAQ

**Does it drain the battery?**
The app updates the bulbs 15 times a second and stops when the garland is hidden or the display sleeps. On battery and in Low Power Mode Glowrim switches to a lighter mode automatically.

**Does it work with multiple displays, the notch, Spaces?**
Multiple displays: yes, the same garland is on every display, with one set of settings for all. Notch: the top garland hangs below the menu bar, so the notch and menu bar icons stay clear; an optional string of lights can follow the notch outline. Spaces: the garland is on every Space.

**It covers something I need.**
Move the pointer there: that part of the garland turns translucent. Or press ⌃⌥⌘G, or pick Hide for 1 hour / Hide until morning in the menu bar icon.

**It stays over a full-screen app, or hides when it should not.**
Press ⌃⌥⌘G to hide or show it. To stop hiding altogether, turn off **Hide in full-screen apps** in Settings › Behavior. Version 1.0.1 misjudged borderless players, an always-visible menu bar and displays that share a Space. Version 1.1.0 fixes this. One case is left: after a borderless game that covered every display closes by itself, the garland can stay hidden until you click or switch apps.

**Will it show up in my screen share?**
It hides while Zoom, Teams or FaceTime is the app in front. If you share from another app, press ⌃⌥⌘G.

**Check for Updates does not work.**
The alert says why: no internet, a GitHub limit on requests from your network, or an unclear answer. The latest version is always on the [releases page](https://github.com/vishnevskyoleg/glowrim/releases/latest).

**I opened a second copy.**
Only one keeps running: the newer version, or the one in Applications if the versions match.

**How do I quit or uninstall?**
Quit from the menu bar icon (⌘Q). To uninstall, first turn off **Launch at login** in Settings › Behavior (or remove Glowrim in System Settings › General › Login Items), then drag Glowrim from Applications to the Trash.

**Are the garlands photos?**
No. The branches are AI-generated images made under Oleg Vishnevsky's direction, then cut out and lit for the app. The cover, the laptop and the film on this page are drawn with AI too. See [LICENSE-ART.md](LICENSE-ART.md).

**Can I use it at work, change it or sell it?**
You can run the official app on a work computer, and change the code for noncommercial use. Selling it or building it into a paid product needs [written permission](COMMERCIAL.md).

## Build from source

Requires Xcode Command Line Tools (Swift 5.9+).

```sh
git clone --depth 1 https://github.com/vishnevskyoleg/glowrim.git
cd glowrim
./build.sh          # → build/Glowrim.app (this Mac's architecture, ad hoc signed)
open build/Glowrim.app
```

`--depth 1` skips the history: version 1.0 carried over 200 MB of source images. They are no longer in the repository, and the app builds without them from the ready sprites in `Sources/Warmwire/Resources`.

`release/make-release.sh` builds the universal app, DMG and zip. Without the `dmgbuild` tool the DMG window has no layout; the app inside is the same.

## Support

- Bugs and ideas: [Issues](https://github.com/vishnevskyoleg/glowrim/issues/new/choose).
- Get notified about next season's version: **Watch › Custom › Releases** at the top of this page, and GitHub will email you when it is out.

## License

Glowrim is source available: you can read, change and share it for noncommercial purposes. Only Oleg Vishnevsky sells it or grants commercial rights.

- **Code, from version 1.0.1:** [PolyForm Noncommercial 1.0.0](LICENSE), with the notes in [NOTICE](NOTICE). The code of version 1.0 stays under MIT.
- **Commercial use:** [ask for written permission](COMMERCIAL.md).
- **Name and logo:** [Glowrim™ rules](TRADEMARKS.md).
- **Garland artwork** (close-ups, sprites, thumbnails, icon, screenshots): [separate license](LICENSE-ART.md). Free to use inside Glowrim for noncommercial purposes and to show in reviews and videos; not for resale or for separate redistribution.

---

## По-русски

**Добавьте себе новогоднего настроения.** Glowrim вешает на экран фотореалистичную гирлянду, клики проходят насквозь. 6 гирлянд, 8 режимов света. Разрешений не просит, в сеть выходит только по кнопке «Проверить обновления». [Сайт на русском](https://glowrim.lovelyfriendly.com/ru/)

<table align="left"><tr><td align="center">
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg"><img src="docs/images/button-mac-ru.png" alt="Скачать Glowrim для Mac" width="390"></a><br>
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg"><b>Glowrim.dmg, версия 1.1.0</b></a><br>macOS 13 и новее, Apple silicon и Intel
</td></tr></table>
<table align="left"><tr><td align="center">
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe"><img src="docs/images/button-windows-ru.png" alt="Скачать Glowrim для Windows, бета" width="390"></a><br>
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe"><b>Glowrim-Setup.exe, бета 0.2.0</b></a><br>Windows 11, Intel и AMD 64-bit
</td></tr></table>
<br clear="both">

**Для Windows пока бета:** ее проверили на одном ноутбуке с Windows 11. [Что получилось](#первый-запуск-на-windows)

**Проверьте до запуска:** [код для Mac](Sources/Warmwire) · [код для Windows](windows) · контрольные суммы [для Mac](https://github.com/vishnevskyoleg/glowrim/releases/latest) и [для Windows](https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-latest) · собрать самому [для Mac](#build-from-source) или [для Windows](windows/README.md#build)

Кнопки всегда качают последнюю версию. Открыли с телефона? Отправьте страницу себе и откройте на компьютере.

**При первом запуске компьютер будет отговаривать.** Apple эту программу не проверяла, у версии для Windows нет цифровой подписи. Что нажать: [на Mac](#первый-запуск-на-mac), [на Windows](#первый-запуск-на-windows).

Обложку, ноутбук и ролик на этой странице сделал ИИ, гирлянда на экране ноутбука взята из программы. Снеговик в комплект не входит.

Исходный код открыт для просмотра, менять и распространять код можно в некоммерческих целях, для коммерческих нужно [письменное разрешение](COMMERCIAL.md).

### Первый запуск на Mac

Откройте DMG, перетащите Glowrim в «Программы» и запускайте оттуда. Приложение не нотаризовано Apple: Apple не проверяла его на вредоносный код. Разрешайте запуск, только если скачали файл отсюда. Для каждой версии это делается один раз.

1. Откройте Glowrim из «Программ». macOS скажет, что не может проверить приложение: нажмите «Готово» (в macOS 13 и 14 там может быть «Отменить» или «ОК»).
2. Откройте «Системные настройки › Конфиденциальность и безопасность» и пролистайте до раздела «Безопасность».
3. Нажмите «Все равно открыть» рядом с Glowrim. Кнопка появляется примерно на час после шага 1.
4. Еще раз «Все равно открыть» и пароль Mac. Дальше эта версия открывается как обычно.

Кнопки нет? Откройте Glowrim из «Программ» еще раз и вернитесь в этот раздел. На рабочем Mac ее мог отключить администратор.

**Обновление.** «Настройки › О программе › Проверить обновления», скачайте новый DMG, выйдите из Glowrim, перетащите новую версию в «Программы» и выберите «Заменить». Настройки сохранятся. Первый запуск macOS попросит разрешить снова.

### Первый запуск на Windows

Это бета. GitHub Actions проверяет ее на Windows Server, а 26 декабря 2026 года версию 0.2.0 запустили на ноутбуке с Windows 11 и одним экраном Full HD. Всего 64 проверки:

- **48 прошли.** Все шесть гирлянд нарисованы правильно, все 1000 кликов, прокруток и перетаскиваний дошли до окна под гирляндой.
- **7 не прошли,** все из-за частоты кадров: огоньки давали примерно 10 кадров в секунду, а тест требует не меньше 12.
- **9 остались без ответа.** Ближе к концу тестировщик сказал, что все зависло, и остановил тест. Причину пока не знаем. Поэтому установку, обновление и удаление на этом ноутбуке не проверили. Второго экрана не было, предупреждение SmartScreen тоже не проверили.

Цифровой подписи у программы нет, поэтому предупредить могут и браузер, и Windows.

1. Скачайте [Glowrim-Setup.exe](https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe). Если браузер придержал файл, откройте список загрузок, нажмите «…» рядом с ним и выберите, что его нужно сохранить.
2. Проверьте файл. Откройте PowerShell из меню «Пуск», вставьте `Get-FileHash "$HOME\Downloads\Glowrim-Setup.exe"` и сравните ответ с суммой SHA-256 на [странице выпуска](https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-latest). Суммы разные: удалите файл.
3. Запустите его. Если SmartScreen напишет «Система Windows защитила ваш компьютер», нажмите «Подробнее» и «Выполнить в любом случае». Пароль администратора не нужен.
4. Значок появится у часов, иногда он спрятан под стрелкой.

Если Glowrim блокирует антивирус или «Интеллектуальное управление приложениями», защиту не отключайте, эту версию лучше пропустить. Обновление, откат и удаление описаны [здесь](windows/README.md#по-русски).

Спрятать гирлянду: ⌃⌥⌘G на Mac, Ctrl+Alt+G на Windows.
