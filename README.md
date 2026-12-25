<p align="center">
  <img src="docs/images/glowrim-logo.jpg" alt="Glowrim, written in Christmas lights" width="900">
</p>

<h3 align="center">Photoreal string lights around your Mac's screen. Clicks go straight through.</h3>

<p align="center">
  Six garlands of fir, spruce and cedar frame every display.<br>
  No permissions. No tracking. Source available.
</p>

<p align="center">
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/images/download-dark.png">
      <img src="docs/images/download-light.png" alt="Download Glowrim for macOS" width="230">
    </picture>
  </a>
</p>

<p align="center">
  <sub>macOS 13+ · Apple silicon &amp; Intel · Not notarized yet: <a href="#first-launch">you allow the first launch in System Settings</a> · <a href="CHANGELOG.md">What's new in 1.1.0</a></sub>
</p>

<p align="center">
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest"><img src="https://img.shields.io/github/v/release/vishnevskyoleg/glowrim?label=release&color=cc272b" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-cc272b" alt="macOS 13+">
  <a href="#license"><img src="https://img.shields.io/badge/license-noncommercial-cc272b" alt="PolyForm Noncommercial license for code, separate license for artwork"></a>
</p>

<p align="center">
  <img src="docs/images/demo.gif" alt="Glowrim: photoreal Christmas lights around the edges of a Mac screen" width="640">
</p>

<p align="center">
  <a href="#six-garlands">Garlands</a> ·
  <a href="#first-launch">First launch</a> ·
  <a href="#why-no-permissions">Privacy</a> ·
  <a href="#faq">FAQ</a> ·
  <a href="#по-русски">По-русски</a>
</p>

---

## What it is

Glowrim hangs a garland along the edges of every display: fir, spruce, cedar, snow-covered branches, with warm bulbs that glow, twinkle and chase each other. The bulbs light up the screen around them, and that glow dims and brightens with the bulbs. It sits on top of your windows but never gets in the way: every click, drag and scroll goes through it to the app underneath.

- **6 photoreal garlands.** Detailed branches and warm bulbs, not cartoon lights.
- **8 light modes, calm to bright.** Twinkle (default), Steady, Candle, Breathe, Wave, Sparks, Chase, Festive (six programs in a loop; after 10 minutes it softens by itself).
- **3 sizes and 3 speeds.** Slim, Medium, Lush; brightness slider.
- **Stays out of the way.** Clicks pass through. The garland turns translucent under the pointer, stops above the Dock, hides in full-screen apps ([a few setups](#faq) can confuse it) and while Zoom, Teams or FaceTime is in front.
- **Calmer while you type.** After about 3 seconds of typing the lights switch to Breathe, and about 10 seconds after your last key press your mode comes back. On by default; the switch is in Settings › Behavior.
- **Respects Reduce Motion.** With Reduce Motion on, the lights stay steady.
- **Several displays.** Each screen gets its own garland, corners included. Light all of them, only the main one, or the ones you pick; a monitor you unplug keeps your choice for when it comes back.
- **Light on the battery.** Bulbs update 15 times a second instead of 120, and on battery or in Low Power Mode the app switches to a lighter energy saver mode by itself.
- **Lives in the menu bar.** The menu shows whether the lights are on, hides them for an hour or until morning, and switches garlands. **⌃⌥⌘G** hides the garland, **⌃⌥⌘,** opens settings.
- **Optional lights around the camera notch** on MacBooks that have one.
- **English and Russian** interface.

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

## Install

1. Download **[Glowrim.dmg](https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg)** (always the latest version, from [Releases](https://github.com/vishnevskyoleg/glowrim/releases/latest)).
2. Open it and drag **Glowrim** onto **Applications**.
3. Open Glowrim from Applications and follow [First launch](#first-launch).

Start it from Applications, not from the disk image or Downloads: Launch at login does not work from there.

**Update.** Click **Check for Updates** in Settings › About, download the new DMG, quit Glowrim, drag the new version onto Applications and choose Replace. Your settings stay. macOS treats every version as a new app, so you allow the first launch again.

Requirements: macOS 13 Ventura or later, Apple silicon or Intel (one universal app).

## First launch

Glowrim is signed ad hoc but **not notarized by Apple** (notarization costs USD 99 a year). macOS blocks such apps on the first launch. Apple has not checked this app for malware, so allow it only if you downloaded it from this repository. The code is here to read or build yourself. You allow each version once.

<table>
  <tr>
    <td width="50%"><img src="docs/images/first-launch-1.png" alt="Drag Glowrim to Applications"></td>
    <td width="50%"><img src="docs/images/first-launch-2.png" alt="macOS dialog: click Done"></td>
  </tr>
  <tr>
    <td><b>1.</b> Drag Glowrim to Applications and open it.</td>
    <td><b>2.</b> macOS says it could not verify the app. Click <b>Done</b> (not Move to Trash). On macOS 13 and 14 the button may be <b>Cancel</b> or <b>OK</b>.</td>
  </tr>
  <tr>
    <td><img src="docs/images/first-launch-3.png" alt="Privacy and Security: Open Anyway"></td>
    <td><img src="docs/images/first-launch-4.png" alt="Confirm with your password"></td>
  </tr>
  <tr>
    <td><b>3.</b> Open <b>System Settings › Privacy &amp; Security</b>, scroll down to Security and click <b>Open Anyway</b>. The button shows up for about an hour after step 2.</td>
    <td><b>4.</b> Click <b>Open Anyway</b> again and enter your Mac password. This version now opens like any other app. After you install an update, macOS asks again.</td>
  </tr>
</table>

<sub>The pictures are simplified diagrams; the real windows look slightly different on each macOS version.</sub>

<details>
<summary>No Open Anyway button?</summary>

Open Glowrim from Applications once more and go back to Privacy &amp; Security. On a work Mac your administrator may have turned the button off: ask them.

If the button still does not appear, this command removes the download mark from this one app, and macOS stops checking it. Use it only for a file whose checksum matches the `.sha256` on the release page:

```sh
xattr -dr com.apple.quarantine /Applications/Glowrim.app
```

Then open Glowrim again.
</details>

## Why no permissions

Most "decorate your Mac" apps ask for Accessibility or Screen Recording access. Glowrim asks for nothing, because it does not need to read or control anything:

- **The garland is a set of transparent windows** that ignore the mouse (`ignoresMouseEvents`). macOS delivers every click to the window underneath. No event tapping, no Accessibility.
- **It never looks at your screen.** No screenshots, no Screen Recording. To hide in full-screen apps it reads the list of open windows: which app each one belongs to, its size and position. macOS gives this to any app without a prompt.
- **It knows where the pointer is and how long ago a key was pressed.** The pointer position makes the garland translucent under it. The time since the last key press is used for **Calmer while I type**, which is on by default. Turn it off in Settings › Behavior and Glowrim stops checking that time. Glowrim does not see which keys you press.
- **Calls are detected by the app in front.** If Zoom, Teams or FaceTime is the active app, the garland hides. It does not touch the camera or microphone.
- **The Dock position** comes from the public Dock preferences, so the garland can stop above it.
- **Settings** are stored in the standard macOS preferences file in `~/Library/Preferences`.

### Privacy

- **No tracking.** No analytics, no crash reporting, no accounts. No background services besides the optional Open at login.
- **One request, only when you click it.** Check for Updates asks GitHub for the latest release of this repository (`api.github.com/repos/vishnevskyoleg/glowrim/releases/latest`) and compares version numbers. The app sends only its own version. As with any website, GitHub also sees your IP address. The links in About just open your browser.
- Check it yourself: the source is in this repository, and a firewall such as Little Snitch or LuLu will show no connections until you click Check for Updates.

## How it compares

| | **Glowrim** | [Festivitas](https://festivitas.app) |
|---|---|---|
| What you see | Photoreal garland around the whole screen | Lights on the Dock and menu bar, falling snow |
| Permissions | None | Accessibility, for the Dock and menu bar lights |
| Price | Free | From €4, one-time |

<sub>Festivitas facts from festivitas.app, checked on 25 December 2026.</sub>

Festivitas is the pick if you want lights on the Dock and menu bar and falling snow. Glowrim is for a real garland framing the whole display.

## FAQ

**Does it drain the battery?**
The app updates the bulbs 15 times a second and stops when the garland is hidden or the display sleeps. On battery and in Low Power Mode Glowrim switches to a lighter mode automatically.

**Does it work with several displays, the notch, Spaces?**
Several displays: yes, each gets its own garland, and in Settings you choose which ones light up. Notch: the top garland hangs below the menu bar, so the notch and menu bar icons stay clear; an optional string of lights can follow the notch outline. Spaces: the garland is on every Space.

**It covers something I need.**
Move the pointer there: that part of the garland turns translucent. Or press ⌃⌥⌘G, or pick Hide for 1 hour / Hide until morning in the menu bar icon.

**It stays over a full-screen app, or hides when it should not.**
Glowrim recognizes full screen by window size and the menu bar, and in version 1.0.1 a few setups confuse it.

- It can stay visible if macOS always shows the menu bar in full screen, if a borderless player is not the active app, if the player floats above all windows, or if you pick something in the Glowrim menu while the app is full screen. Press ⌃⌥⌘G to hide it.
- It can hide for no reason over a window that fills the desktop if both the menu bar and the Dock hide automatically, or on a second display if "Displays have separate Spaces" is off. Turn off **Hide in full-screen apps** in Settings › Behavior.

**Will it show up in my screen share?**
It hides while Zoom, Teams or FaceTime is the app in front. If you share from another app, press ⌃⌥⌘G.

**Check for Updates does not work.**
The alert says why: no internet, a GitHub limit on requests from your network, or an unclear answer. The latest version is always on the [releases page](https://github.com/vishnevskyoleg/glowrim/releases/latest).

**I opened a second copy.**
Only one keeps running: the newer version, or the one in Applications if the versions match.

**How do I quit or uninstall?**
Quit from the menu bar icon (⌘Q). To uninstall, first turn off **Launch at login** in Settings › Behavior (or remove Glowrim in System Settings › General › Login Items), then drag Glowrim from Applications to the Trash.

**Why is it free?**
It is a holiday gift.

**Are the garlands photos?**
No. The branches are AI-generated images made under Oleg Vishnevsky's direction, then cut out and lit for the app. See [LICENSE-ART.md](LICENSE-ART.md).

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
- Get told about next season's version: **Watch › Custom › Releases** at the top of this page, and GitHub will email you when it is out.

## License

Glowrim is source available, not open source: you can read, change and share it for noncommercial purposes. Only Oleg Vishnevsky sells it or grants commercial rights.

- **Code, from version 1.0.1:** [PolyForm Noncommercial 1.0.0](LICENSE), with the notes in [NOTICE](NOTICE). The code of version 1.0 stays under MIT.
- **Commercial use:** [ask for written permission](COMMERCIAL.md).
- **Name and logo:** [Glowrim™ rules](TRADEMARKS.md).
- **Garland artwork** (close-ups, sprites, thumbnails, icon, screenshots): [separate license](LICENSE-ART.md). Free to use inside Glowrim for noncommercial purposes and to show in reviews and videos; not for resale or for separate redistribution.

---

## По-русски

**Glowrim** вешает фотореалистичную гирлянду по краям экрана Mac. Клики проходят насквозь, разрешений не просит, в сеть выходит только по кнопке «Проверить обновления». 6 гирлянд, 8 режимов мигания, macOS 13+, Apple silicon и Intel. Исходный код открыт для просмотра, некоммерческое использование бесплатно, для коммерческого нужно [письменное разрешение](COMMERCIAL.md).

**Установка.** Скачайте DMG из [Releases](https://github.com/vishnevskyoleg/glowrim/releases/latest), перетащите Glowrim в «Программы» и открывайте оттуда.

**Первый запуск.** Приложение не нотаризовано Apple (это стоит 99 USD в год): Apple не проверяла его на вредоносный код. Разрешайте запуск, только если скачали файл отсюда. Для каждой версии это делается один раз:

1. Откройте Glowrim из «Программ». macOS скажет, что не может проверить приложение: нажмите «Готово» (в macOS 13 и 14 там может быть «Отменить» или «ОК»).
2. Откройте «Системные настройки › Конфиденциальность и безопасность» и пролистайте до раздела «Безопасность».
3. Нажмите «Все равно открыть» рядом с Glowrim. Кнопка появляется примерно на час после шага 1.
4. Еще раз «Все равно открыть» и пароль Mac. Дальше эта версия открывается как обычно.

**Обновление.** «Настройки › О программе › Проверить обновления», скачайте новый DMG, выйдите из Glowrim, перетащите новую версию в «Программы» и выберите «Заменить». Настройки сохранятся. Первый запуск macOS попросит разрешить снова.

Спрятать гирлянду: ⌃⌥⌘G.
