# Glowrim for Windows, beta

A photoreal garland along the edges of every display on Windows 11. Clicks, drags and scrolling go through it to the window underneath. [По-русски](#по-русски)

**Not tested on an ordinary Windows 11 PC yet.** [GitHub Actions](../.github/workflows/windows.yml) builds and tests it on Windows Server with a virtual display.

## What it does

- Six garlands and eight light modes from the Mac app. Three sizes, three speeds, brightness, a choice of edges.
- One garland on every display, at the scale set in Windows. The settings are shared, and the garland appears on a new display by itself.
- An optional New Year sign at the top: marquee letters, neon or wire.
- Hides on the display where an app is full screen, and while Zoom or Teams is in front. A call in a browser is not detected. Dims near the pointer.
- Calmer light while you type. Glowrim sees only the time of the last input and whether the pointer moves, never the keys. So a few seconds of scrolling or clicking in one place count as typing too.
- Fewer frames on battery, and an offer to switch to a calm pattern when it is below 20%.
- A tray icon next to the clock: garland, light mode, calmer for an hour, hide for an hour or until morning, settings, exit. Windows 11 may keep the icon under the arrow.
- **Ctrl+Alt+G** hides and shows the lights, **Ctrl+Alt+,** opens the settings. You can change both or turn them off.
- 12 languages: English, Russian, Kazakh, German, Spanish, French, Italian, Polish, Brazilian Portuguese, Japanese, Simplified and Traditional Chinese. Glowrim follows the language of Windows, or pick one in Settings › Behavior.
- Start at sign-in is off until you turn it on in Settings.
- No administrator rights. It goes online only when you choose Check for updates, see [Privacy](#privacy).

Lights around a camera notch exist only on Mac. Windows 10 and Windows on Arm are not supported.

## Privacy

Glowrim collects nothing and has no analytics. **Check for updates** asks GitHub for the list of releases. The request has the version of Glowrim and nothing about you or your PC; like any website, GitHub sees your IP address. Glowrim never downloads or installs anything by itself: if there is a newer version, a button opens its page in your browser.

## Install

You need 64-bit Windows 11 on an Intel or AMD processor. Pick one of the two files. These links always give the newest beta; on the [releases page](https://github.com/vishnevskyoleg/glowrim/releases) the same files have the version in the name.

- [Glowrim-Setup.exe](https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe) installs Glowrim for your account and adds it to the Start menu. No administrator password.
- [Glowrim-Portable.zip](https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Portable.zip) runs without installation: unpack it into a folder of its own, then start `Glowrim.exe`. Don't start it from inside the ZIP.

**The browser and Windows will probably warn you.** Glowrim has no digital signature.

1. The browser may hold the download back. Open its list of downloads, click … next to the file and choose Keep. The words differ between browsers.
2. Check that the file came from [this repository](https://github.com/vishnevskyoleg/glowrim/releases). Then open PowerShell from the Start menu and paste this line. If the file is not in Downloads, change the path:

   ```powershell
   Get-FileHash "$HOME\Downloads\Glowrim-Setup.exe"
   ```

   Compare the result with the SHA-256 on the [release page](https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-latest). Capital and small letters are the same here. If the sums differ, delete the file.
3. Start the file. If SmartScreen says "Windows protected your PC", choose More info, then Run anyway.

If Smart App Control or your antivirus blocks Glowrim, leave the protection on and skip this version.

## Update

Choose Check for updates in the tray menu or in Settings › About. Then run the new installer over the old version. It closes Glowrim, replaces the program and keeps your settings and the start at sign-in. For the ZIP: choose Exit in the tray menu, then replace the files in the folder.

## Go back to an earlier version

1. Choose Exit in the tray menu.
2. Run the installer of the earlier version over the new one, or unpack its ZIP over the files in your folder.
3. Your settings stay. If the earlier version doesn't know a new setting, it ignores it, and the newer file is kept next to it as `settings.newer-1.json`.

Betas 0.1.x were ZIP only and kept no settings. To return to one, remove 0.2.0 and unpack the old ZIP into a new folder.

## Remove

- Installed: Windows Settings › Apps › Installed apps › Glowrim › Uninstall. Glowrim closes, and its files, shortcut and start at sign-in are removed. You choose whether to delete the settings.
- ZIP: turn off start at sign-in in Settings, choose Exit in the tray menu, delete the folder. The settings are in `%LOCALAPPDATA%\Glowrim`.

## Command line

`Glowrim.exe --steady`, `--twinkle`, `--hide`, `--show`, `--settings`, `--exit`. The command goes to the running copy. Without a command a second copy opens the settings of the first. Exit codes: 0 done, 1 failed to start, 3 not running, 4 no answer, 5 unknown option.

The installer takes the usual [Inno Setup options](https://jrsoftware.org/ishelp/topic_setupcmdline.htm), for example `/VERYSILENT /DIR="D:\Glowrim"`. A silent removal keeps the settings unless you add `/DELETESETTINGS`:

```powershell
& "$env:LOCALAPPDATA\Programs\Glowrim\unins000.exe" /VERYSILENT /DELETESETTINGS
```

## Build

Visual Studio 2022 or 2026 with C++ and the Windows SDK, CMake 3.21 or later, Python 3.8 or later. From the root of the repository:

```powershell
cmake -S windows -B windows/build/msvc -A x64
cmake --build windows/build/msvc --config Release
ctest --test-dir windows/build/msvc -C Release --output-on-failure
```

The images come from the Mac app in `Sources/Warmwire/Resources` and are built into the EXE. For the installer and the ZIP add [Inno Setup 6.7](https://jrsoftware.org/isdl.php) and PowerShell 7:

```powershell
./windows/installer/build.ps1 -Exe windows/build/msvc/Release/Glowrim.exe -Icon windows/build/msvc/Glowrim.ico -Out windows/build/release
```

The script signs the files only when `GLOWRIM_SIGN_PFX` (a `.pfx` file in Base64) and `GLOWRIM_SIGN_PASSWORD` are set. `installer/test.ps1` installs, updates and removes Glowrim for real, so run it only on a test machine.

[CONTRACT.md](CONTRACT.md) explains the code. `package/` holds a guided test for a Windows 11 PC, in Russian. `tests/` holds the automatic checks.

## License

Source available, free for noncommercial use. Everything in `windows/` is under the [PolyForm Noncommercial License 1.0.0](LICENSE), in every version starting with 0.1.2. See [NOTICE](NOTICE), the [artwork license](package/license/LICENSE-ART.md), [commercial use](package/license/COMMERCIAL.md) and [name rules](package/license/TRADEMARKS.md).

## По-русски

Гирлянда по краям всех экранов на Windows 11. Клики проходят сквозь нее. На обычном ПК с Windows 11 программу еще не проверяли, только на Windows Server в GitHub Actions.

**Установка.** Скачайте [Glowrim-Setup.exe](https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Setup.exe), пароль администратора не нужен. Или распакуйте [Glowrim-Portable.zip](https://github.com/vishnevskyoleg/glowrim/releases/download/windows-latest/Glowrim-Portable.zip) в отдельную папку и запустите `Glowrim.exe`.

**Предупреждение Windows.** Цифровой подписи у программы нет, поэтому предупредить могут и браузер, и Windows.

1. Браузер может придержать файл. Откройте список загрузок, нажмите «…» рядом с файлом и выберите, что его нужно сохранить.
2. Скачивайте только [отсюда](https://github.com/vishnevskyoleg/glowrim/releases). Откройте PowerShell из меню «Пуск» и вставьте строку. Если файл лежит не в «Загрузках», поменяйте путь:

   ```powershell
   Get-FileHash "$HOME\Downloads\Glowrim-Setup.exe"
   ```

   Сравните ответ с суммой SHA-256 на [странице выпуска](https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-latest), большие и маленькие буквы здесь одинаковы. Суммы разные: удалите файл.
3. Запустите файл. Если SmartScreen пишет «Система Windows защитила ваш компьютер», нажмите «Подробнее» и «Выполнить в любом случае».

Если программу блокирует «Интеллектуальное управление приложениями» или антивирус, защиту не отключайте.

**Сеть.** Программа выходит в сеть, только когда вы нажимаете «Проверить обновления». GitHub получает номер версии Glowrim и, как любой сайт, видит ваш IP-адрес. Сама она ничего не скачивает.

**Обновление.** Нажмите «Проверить обновления» в меню у часов, затем запустите новый установщик поверх старой версии. Настройки и автозапуск сохранятся.

**Откат.** Нажмите «Выход» в меню у часов и запустите установщик прошлой версии поверх новой. Настройки останутся, незнакомые прошлая версия пропустит. Беты 0.1.x были только в ZIP: удалите 0.2.0 и распакуйте старый архив в новую папку.

**Удаление.** «Параметры › Приложения › Установленные приложения › Glowrim › Удалить». Программа закроется сама, автозапуск уберется, про настройки будет вопрос. Для ZIP: выключите автозапуск в настройках, нажмите «Выход» и удалите папку.
