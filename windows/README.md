# Glowrim for Windows, early beta

A spruce branch with warm bulbs in the top left corner of the main display. Clicks go through it. The app for Mac is a finished product; this is the first step of the Windows version.

**Not tested on a real Windows 11 PC yet.** The parts that need no person are built and tested by [GitHub Actions](../.github/workflows/windows.yml) on Windows Server.

## What it does

- One branch, 512 × 224 physical pixels, always on top.
- Clicks, drags and scrolling go to the window underneath. The branch never takes focus.
- Steady or twinkling light, 15 frames a second by design. No drawing while hidden.
- A tray icon with Steady, Twinkle, Hide and Exit. Windows 11 may keep it under the arrow next to the clock.
- No network, no settings file, no administrator rights, no autostart.

## What is missing

- The full garland around the screen, the other five models and all the light modes of the Mac app.
- Other displays, scaling with the Windows display scale, hiding in full-screen apps.
- Settings, autostart, an installer, updates and a digital signature.

## Command line

`Glowrim.exe --steady`, `--twinkle`, `--hide`, `--show`, `--exit`. The command goes to the running copy. Exit codes: 0 done, 1 failed to start, 3 not running, 4 no answer, 5 unknown option.

## Build

Visual Studio 2022 or 2026 with C++ and the Windows SDK, CMake 3.21 or later, Python 3.8 or later. From the root of the repository:

```powershell
cmake -S windows -B windows/build/msvc -A x64
cmake --build windows/build/msvc --config Release
ctest --test-dir windows/build/msvc -C Release --output-on-failure
```

The app appears in `windows/build/msvc/Release/Glowrim.exe`. The images come from the Mac app in `Sources/Warmwire/Resources` and are built into the EXE.

`package/` holds a guided test for a Windows 11 PC, in Russian. `tests/` holds the automatic checks.

## License

Everything in `windows/` is under the [PolyForm Noncommercial License 1.0.0](LICENSE), in every version starting with 0.1.2. See [NOTICE](NOTICE), the [artwork license](package/license/LICENSE-ART.md), [commercial use](package/license/COMMERCIAL.md) and [name rules](package/license/TRADEMARKS.md).
