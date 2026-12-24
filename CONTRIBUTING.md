# Contributing to Glowrim

Thanks for helping. Glowrim is a small, seasonal macOS app, so the bar is simple: keep it light, keep it permission-free.

## Build

Requires macOS 13+ and Xcode Command Line Tools (Swift 5.9+).

```sh
./build.sh                 # → build/Glowrim.app for this Mac's architecture, ad hoc signed
open build/Glowrim.app
```

`release/make-release.sh` builds the universal DMG and zip exactly like the published ones.

## Ground rules

- **No new permissions.** No Accessibility, Screen Recording, camera, microphone or event taps. If a feature needs one, open an issue first.
- **No network calls** except Check for Updates, and only when the user clicks it.
- **Mind the load.** The garland runs all day. Measure CPU and WindowServer before and after a change that touches `Blink.swift` or `Garland.swift` (`tools/cpu.sh`).
- **Artwork is not MIT.** The garland images are under [LICENSE-ART.md](LICENSE-ART.md); don't add, regenerate or modify them in a pull request.
- **Texts in both languages.** Every new interface string goes through `L("…")` with an English entry in `Settings.swift`.

## Pull requests

Small and focused, one change per PR, with a short description of what you checked. The `Build` workflow must pass.
