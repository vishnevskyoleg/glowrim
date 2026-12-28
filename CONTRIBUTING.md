# Contributing to Glowrim

Thanks for helping. The most useful things are bug reports and ideas: [open an issue](https://github.com/vishnevskyoleg/glowrim/issues/new/choose).

## Outside code is not accepted

Please don't send pull requests or paste patches into issues. Glowrim is source available: free for noncommercial use, with commercial rights kept by Oleg Vishnevsky. Code added to this repository by someone else would come under the same noncommercial license, and Oleg could not include it in a commercial version without a separate agreement with its author.

If you have a fix, describe the problem and how to reproduce it. If your code is needed, Oleg will offer a written agreement first.

You can still change Glowrim for yourself and share your version free of charge under [LICENSE](LICENSE), [LICENSE-ART.md](LICENSE-ART.md) and [TRADEMARKS.md](TRADEMARKS.md).

## Build

Requires macOS 13+ and Xcode Command Line Tools (Swift 5.9+).

```sh
./build.sh                 # → build/Glowrim.app for this Mac's architecture, ad hoc signed
open build/Glowrim.app
```

`release/make-release.sh` builds the universal DMG and zip exactly like the published ones.

## Ground rules

These are the rules Glowrim is built by. They also help if you change it for yourself.

- **No new permissions.** No Accessibility, Screen Recording, camera, microphone or event taps. If a feature needs one, open an issue first.
- **No network calls** except Check for Updates, and only when the user clicks it.
- **Mind the load.** The garland runs all day. Measure CPU and WindowServer before and after a change that touches `Blink.swift` or `Garland.swift` (`tools/cpu.sh`).
- **Artwork has its own license.** The garland images are under [LICENSE-ART.md](LICENSE-ART.md), not under the code license.
- **Texts in every language.** Every new interface string goes through `L("…")` with an entry in `Strings.swift` (English) and in every `Strings.<language>.swift`. On Windows it is a line in `core/strings.cpp` and in every file of `core/languages`; the build stops if one is missing.

## Pull requests

Only for collaborators invited by Oleg: small and focused, one change per PR, with a short description of what you checked. The `Build` workflow must pass.
