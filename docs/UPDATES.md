# Update feed

**Check for Updates** in Glowrim makes one request, only when clicked, to the GitHub API:

```
https://api.github.com/repos/vishnevskyoleg/glowrim/releases/latest
```

It reads four fields of the latest published release:

| Field | Used for |
|---|---|
| `tag_name` | Version, `v1.0.1` → `1.0.1`, compared part by part with the app's version |
| `body` | Release notes in the alert: the English part before "Что нового" or the Russian part after it, Markdown removed, up to 12 lines |
| `html_url` | The Download button opens this page if it is a release of this repository, otherwise the latest release |
| `assets` | A release without a `.dmg` is not offered: it is not for the Mac |

So the release process is the feed: publish a release with a tag like `v1.0.1`, short notes, and the files `Glowrim.dmg` and `Glowrim.zip`. The app never downloads or replaces itself: the build is not notarized, and the browser download plus the usual first launch is the honest path. The request carries only a `User-Agent` with the app name and version.

Stable download link for the website and README, always the newest DMG:

```
https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg
```

Tags must be digits and dots with an optional `v`. A release for another system must not become "latest": versions 1.0 and 1.0.1 would say there is nothing new, and the DMG link above would break. Publish it with `gh release create --latest=false`.

| What happened | What the app says |
|---|---|
| No network, address not found | Check your internet connection |
| 403 or 429 with a rate limit | GitHub limits requests, with the time to try again |
| Any other error, no answer in 10 seconds, a Wi-Fi login page | No usable answer from GitHub |

`tools/selfcheck/install.sh` runs these cases against a local server.

## Extra feeds in this repository

`release/make-release.sh` writes these next to the DMG; copy them here with the release. The app does not read them.

| File | For |
|---|---|
| [`updates.json`](../updates.json) | People and scripts: version, both download links, sizes, sha256 |
| [`appcast.xml`](../appcast.xml) | [Sparkle 2](https://sparkle-project.org), if the app adopts it later. Not signed with an EdDSA key; with Sparkle, sign the DMG with `sign_update` and add `sparkle:edSignature` to the `enclosure` |

## Two systems in one repository

| | Mac | Windows |
|---|---|---|
| Tag | `v1.1.0` | `windows-v0.2.0` |
| Marked as | Latest | Pre-release, never Latest |
| The app asks for | `releases/latest` | `releases`, and looks only at `windows-v…` tags |
| Link that never changes | `releases/latest/download/Glowrim.dmg` | `releases/download/windows-latest/Glowrim-Setup.exe` |

GitHub has one Latest per repository, and the Mac keeps it. So Windows has an extra pre-release, `windows-latest`: the same files as in the newest `windows-v…`, with names that have no version. Replace them with every Windows release. Neither app offers `windows-latest` as an update.

Never tag a Windows release `v1.2.0` and make it Latest: Glowrim 1.0.1 for Mac would offer it to Mac users.
