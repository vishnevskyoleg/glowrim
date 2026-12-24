# Update feed

**Check for Updates** in Glowrim makes one request, only when clicked, to the GitHub API:

```
https://api.github.com/repos/vishnevskyoleg/glowrim/releases/latest
```

It reads three fields of the latest published release:

| Field | Used for |
|---|---|
| `tag_name` | Version, `v1.0.1` → `1.0.1`, compared part by part with the app's version |
| `body` | Release notes shown in the "Version X is available" alert |
| `html_url` | The Download button opens this release page in the browser |

So the release process is the feed: publish a release with a tag like `v1.0.1`, short notes, and the files `Glowrim.dmg` and `Glowrim.zip`. The app never downloads or replaces itself: the build is not notarized, and the browser download plus the usual first launch is the honest path. The request carries only a `User-Agent` with the app name and version.

Stable download link for the website and README, always the newest DMG:

```
https://github.com/vishnevskyoleg/glowrim/releases/latest/download/Glowrim.dmg
```

## Extra feeds in this repository

`release/make-release.sh` also rewrites these on every build. The app does not read them.

| File | For |
|---|---|
| [`updates.json`](../updates.json) | People and scripts: version, both download links, sizes, sha256 |
| [`appcast.xml`](../appcast.xml) | [Sparkle 2](https://sparkle-project.org), if the app adopts it later. Not signed with an EdDSA key; with Sparkle, sign the DMG with `sign_update` and add `sparkle:edSignature` to the `enclosure` |
