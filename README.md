<!-- Верх README по разбору командой 24.12 (выпуск п. 5, вариант B: пока без нотаризации).
     docs/images/glowrim-logo.jpg = бренд/лого-гирлянда (надпись лампочками в рамке из гирлянды; надпись проводом — решение Олега).
     После Developer ID: строку sub заменить на «Signed and notarized by Apple», раздел First launch сократить до одной строки. -->
<p align="center">
  <img src="docs/images/glowrim-logo.jpg" alt="Glowrim, written in Christmas lights" width="900">
</p>

<h3 align="center">Photoreal string lights around your Mac's screen. Clicks go straight through.</h3>

<p align="center">
  Six garlands built from close-up photos of fir, spruce and cedar frame every display.<br>
  No permissions. No tracking. Open source.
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
  or <code>brew install --cask vishnevskyoleg/tap/glowrim</code>
</p>

<p align="center">
  <sub>macOS 13+ · Apple silicon &amp; Intel · Not notarized yet: <a href="#first-launch">first launch needs one click in System Settings</a> · <a href="CHANGELOG.md">What's new in 1.0</a></sub>
</p>

<p align="center">
  <a href="https://github.com/vishnevskyoleg/glowrim/releases/latest"><img src="https://img.shields.io/github/v/release/vishnevskyoleg/glowrim?label=release&color=cc272b" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-cc272b" alt="macOS 13+">
  <a href="#license"><img src="https://img.shields.io/badge/license-MIT%20%2B%20art-cc272b" alt="MIT for code, separate license for artwork"></a>
</p>

<!-- Герой: docs/images/demo.gif = promo-video/out/readme/glowrim-readme.gif, 640 px родной ширины (без растяжения).
     Видео-герой 1600×1000 с окнами — после согласованной записи экрана: загрузить перетаскиванием в редактор README
     на GitHub (ссылка user-attachments), GIF оставить запасным. -->
<p align="center">
  <img src="docs/images/demo.gif" alt="Glowrim: photoreal Christmas lights around the edges of a Mac screen" width="640">
</p>

<p align="center">
  <a href="https://lovelyfriendly.com/garland">Website</a> ·
  <a href="#six-garlands">Garlands</a> ·
  <a href="#first-launch">First launch</a> ·
  <a href="#why-no-permissions">Privacy</a> ·
  <a href="#faq">FAQ</a> ·
  <a href="#по-русски">По-русски</a>
</p>

---

## What it is

Glowrim hangs a garland along the edges of every display: fir, spruce, cedar, snow-covered branches, with warm bulbs that glow, twinkle and chase each other. The bulbs light up the screen around them, and that glow dims and brightens with the bulbs. It sits on top of your windows but never gets in the way: every click, drag and scroll goes through it to the app underneath.

- **6 photoreal garlands.** Built from close-up photos, not cartoon bulbs.
- **8 light modes, calm to bright.** Twinkle (default), Steady, Candle, Breathe, Wave, Sparks, Chase, Festive (six programs in a loop; after 10 minutes it softens by itself).
- **3 sizes and 3 speeds.** Slim, Medium, Lush; brightness slider.
- **Stays out of the way.** Clicks pass through. The garland turns translucent under the pointer, stops above the Dock, hides in full-screen apps and while Zoom, Teams or FaceTime is in front.
- **Respects Reduce Motion.** With Reduce Motion on, the lights stay steady.
- **Every display.** Each screen gets its own garland, corners included.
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
3. Open Glowrim from Applications and follow [First launch](#first-launch) once.

Requirements: macOS 13 Ventura or later, Apple silicon or Intel (one universal app).

### Install with Homebrew

```sh
brew install --cask vishnevskyoleg/tap/glowrim
```

Homebrew saves you the download, not the first-launch step below: macOS still asks once.

## First launch

Glowrim is signed ad hoc but **not notarized by Apple** (notarization costs USD 99 a year). macOS blocks such apps on the first launch. You allow it once, it takes about a minute, and the code is right here if you want to check it or build it yourself.

<table>
  <tr>
    <td width="50%"><img src="docs/images/first-launch-1.png" alt="Drag Glowrim to Applications"></td>
    <td width="50%"><img src="docs/images/first-launch-2.png" alt="macOS dialog: click Done"></td>
  </tr>
  <tr>
    <td><b>1.</b> Drag Glowrim to Applications and open it.</td>
    <td><b>2.</b> macOS says it could not verify the app. Click <b>Done</b> (not Move to Trash).</td>
  </tr>
  <tr>
    <td><img src="docs/images/first-launch-3.png" alt="Privacy and Security: Open Anyway"></td>
    <td><img src="docs/images/first-launch-4.png" alt="Confirm with your password"></td>
  </tr>
  <tr>
    <td><b>3.</b> Open <b>System Settings › Privacy &amp; Security</b>, scroll down to Security and click <b>Open Anyway</b>. The button shows up for about an hour after step 2.</td>
    <td><b>4.</b> Click <b>Open Anyway</b> again and enter your Mac password. From now on Glowrim opens like any other app.</td>
  </tr>
</table>

<sub>The pictures are simplified diagrams; the real windows look slightly different on each macOS version.</sub>

<details>
<summary>No Open Anyway button? Terminal fallback</summary>

Only if the button does not appear. This removes the download quarantine flag from this one app:

```sh
xattr -dr com.apple.quarantine /Applications/Glowrim.app
```

Then open Glowrim again.
</details>

## Why no permissions

Most "decorate your Mac" apps ask for Accessibility or Screen Recording access. Glowrim asks for nothing, because it does not need to read or control anything:

- **The garland is a set of transparent windows** that ignore the mouse (`ignoresMouseEvents`). macOS delivers every click to the window underneath. No event tapping, no Accessibility.
- **It never looks at your screen.** No screenshots, no Screen Recording. To hide in full-screen apps it reads only window frames, which macOS gives to any app without a prompt.
- **Calls are detected by the app in front.** If Zoom, Teams or FaceTime is the active app, the garland hides. It does not touch the camera or microphone.
- **The Dock position** comes from the public Dock preferences, so the garland can stop above it.
- **Settings** are stored in the standard macOS preferences file in `~/Library/Preferences`.

### Privacy

- **No tracking.** No analytics, no crash reporting, no accounts. No background services besides the optional Open at login.
- **One request, only when you click it.** Check for Updates asks GitHub for the latest release of this repository (`api.github.com/repos/vishnevskyoleg/glowrim/releases/latest`) and compares version numbers. Nothing about you or your Mac is sent besides the app version. Support the Author and Website just open your browser.
- Check it yourself: the source is in this repository, and a firewall such as Little Snitch or LuLu will show no connections until you click Check for Updates.

## How it compares

| | **Glowrim** | [Festivitas](https://festivitas.app) |
|---|---|---|
| What you see | Photoreal garland around the whole screen | Lights on the Dock and menu bar, snow on windows |
| Permissions | None | Accessibility, for the Dock and menu bar lights |
| Price | Free, pay what you want | From €4, one-time |
| Source code | Open (MIT for code) | Closed |

<sub>Festivitas facts from festivitas.app, checked on 24 December 2026.</sub>

Festivitas is the pick if you want lights on the Dock and menu bar and snow on your windows. Glowrim is for a real garland framing the whole display.

## FAQ

**Does it drain the battery?**
The lights are animated by the macOS render server, and their brightness updates 15 times a second. On battery and in Low Power Mode Glowrim switches to a lighter mode automatically.

**Does it work with several displays, the notch, Spaces?**
Several displays: yes, each gets its own garland. Notch: the top garland hangs below the menu bar, so the notch and menu bar icons stay clear; an optional string of lights can follow the notch outline. Spaces: the garland is on every Space.

**It covers something I need.**
Move the pointer there: that part of the garland turns translucent. Or press ⌃⌥⌘G, or pick Hide for 1 hour / Hide until morning in the menu bar icon.

**Will it show up in my screen share?**
It hides while Zoom, Teams or FaceTime is the app in front. If you share from another app, press ⌃⌥⌘G.

**How do I quit or uninstall?**
Quit from the menu bar icon (⌘Q). To uninstall, first turn off **Launch at login** in Settings › Behavior (or remove Glowrim in System Settings › General › Login Items), then drag Glowrim from Applications to the Trash. With Homebrew: `brew uninstall --zap --cask glowrim`.

**Why is it free?**
It is a holiday gift. If it made your desk nicer, you can [pay what you want](https://lovelyfriendly.com/garland#support) or press the Sponsor button.

## Build from source

Requires Xcode Command Line Tools (Swift 5.9+).

```sh
git clone https://github.com/vishnevskyoleg/glowrim.git
cd glowrim
./build.sh          # → build/Glowrim.app (this Mac's architecture, ad hoc signed)
open build/Glowrim.app
```

`release/make-release.sh` builds the universal DMG and zip exactly like the published ones.

## Support

- Bugs and ideas: [Issues](https://github.com/vishnevskyoleg/glowrim/issues/new/choose).
- Pay what you want: [lovelyfriendly.com/garland#support](https://lovelyfriendly.com/garland#support).
- Get told about next season's version: **Watch › Custom › Releases** at the top of this page, and GitHub will email you when it is out.
- Website: [lovelyfriendly.com/garland](https://lovelyfriendly.com/garland).

## License

- **Code:** [MIT](LICENSE).
- **Garland artwork** (close-ups, sprites, thumbnails, icon, screenshots): [separate license](LICENSE-ART.md). Free to use inside Glowrim and to show in reviews and videos; not for resale or for separate redistribution.

---

## По-русски

**Glowrim** вешает фотореалистичную гирлянду по краям экрана Mac. Клики проходят насквозь, разрешений не просит, в сеть выходит только по кнопке «Проверить обновления». 6 гирлянд, 8 режимов мигания, macOS 13+, Apple silicon и Intel.

**Установка.** Скачайте DMG из [Releases](https://github.com/vishnevskyoleg/glowrim/releases/latest), перетащите Glowrim в «Программы».

**Первый запуск.** Приложение не нотаризовано Apple (это стоит 99 USD в год), поэтому один раз нужно разрешить запуск:

1. Откройте Glowrim из «Программ». macOS скажет, что не может проверить приложение: нажмите «Готово».
2. Откройте «Системные настройки › Конфиденциальность и безопасность» и пролистайте до раздела «Безопасность».
3. Нажмите «Все равно открыть» рядом с Glowrim. Кнопка появляется примерно на час после шага 1.
4. Еще раз «Все равно открыть» и пароль Mac. Дальше приложение открывается как обычно.

Спрятать гирлянду: ⌃⌥⌘G. Сайт: [lovelyfriendly.com/garland](https://lovelyfriendly.com/garland).
