<div align="center">

<img src="lib/assets/icons/app_icon_mint.png" alt="Divergent" width="120" />

# Divergent

**Anime and manga, in one place.**

[![Release](https://img.shields.io/github/v/release/sofikuw/anImestream?style=flat-square&color=2ea44f&label=release)](https://github.com/sofikuw/anImestream/releases)
[![License](https://img.shields.io/badge/license-GPL--3.0--only-blue?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20iOS-lightgrey?style=flat-square)](#platforms)

</div>

Divergent is a standalone build of [anImestream](https://github.com/frostnova721/animestream).
It runs the same Dart source under its own name, application ID and icon, so it
installs alongside the upstream app and keeps its own settings and library.

## Install

Builds are published on the [releases page](https://github.com/sofikuw/anImestream/releases).

**Android** — download the universal APK, or the per-ABI APK for your device
(`arm64-v8a` on most phones), then allow installation from your browser or file
manager when prompted. Android 7.0 (API 24) or newer is required.

**iOS** — download the unsigned `.ipa` and sideload it with AltStore, Sideloadly
or a similar tool. There is no App Store build.

## Features

- **Discover** — trending and popular anime, recommendations, and this season's
  releases, followed by trending manga.
- **Stream** — built-in sources and installable extensions, with subtitles,
  gesture controls, speed control, wakelock, picture-in-picture and a floating
  mini player.
- **Read** — manga chapters from the same sources, with progress tracking and
  per-chapter downloads.
- **Track** — AniList, MyAnimeList and Kitsu, including progress updates.
- **Offline** — download episodes and chapters and watch or read them later.
- **Resume** — continue watching and reading from the home screen, with or
  without an account.

## Platforms

| Capability | Android | iOS |
| --- | :---: | :---: |
| Anime streaming | Yes | Yes |
| Manga reading | Yes | Partial |
| Search and discovery | Yes | Yes |
| AniList / MAL / Kitsu | Yes | Yes |
| Downloads | Yes | Partial |
| Mini player and PiP | Yes | Yes |
| Background downloads | Yes | No |
| Discord Rich Presence | Yes | No |
| Android TV | Yes | — |

On iOS, a download pauses when the app is suspended instead of continuing in the
background, and imported manga must be opened from inside the app. Discord Rich
Presence is not available on iOS: it relies on the Discord gateway sign-in flow
that is only supported on Android and desktop.

## Build

Requires Flutter `3.47.1` and Dart `>=3.13.0`; Android builds need JDK 17 and the
Android SDK, iOS builds need Xcode 16+ and CocoaPods.

```bash
git clone https://github.com/sofikuw/anImestream.git
cd anImestream
git checkout divergent
flutter pub get
flutter run
```

Release builds:

```bash
flutter build apk --release                          # universal APK
flutter build apk --release --split-per-abi          # smaller per-ABI APKs
flutter build ios --release --no-codesign            # unsigned iOS app
```

Optional integrations read their credentials from an env file:

```bash
cp .env_example .env
flutter build apk --release --dart-define-from-file=.env
```

The app starts without it; the affected integrations are simply unavailable.
Never commit `.env`. A release built without the keystore secrets is signed with
a throwaway key and cannot upgrade an existing install.

## Extensions

Anime and manga providers are installed at runtime from HTTPS catalogs in
**Settings → Manage Providers**. Each provider is a JavaScript module with a
declared entrypoint digest and host allowlist; it is verified before it runs and
executes in an isolated runtime without access to app cookies, sessions or the
filesystem.

The format is documented in
[docs/provider-repository-format.md](docs/provider-repository-format.md).
Tachiyomi, Aniyomi and Mihon extensions are Kotlin APKs and are not supported.

Only install catalogs you trust: extensions run third-party code.

## Branches

| | `divergent` | `master` |
| --- | --- | --- |
| Purpose | Standalone build | Upstream-tracking build |
| Display name | Divergent | anImestream |
| Application ID | `divergent.sofikuw.anImestream` | `app.animestream` |

Both builds can be installed side by side. Run
`bash branches/apply-identity.sh divergent` to apply the identity to a working
tree; see [branches/README.md](branches/README.md) for the descriptor schema.

## Development

```bash
flutter analyze
flutter test
```

Keep pull requests focused, and describe any platform-specific behaviour you
could not verify. Release history is in [changelog.md](changelog.md).

## Credits

- **Original project:** [frostnova721](https://github.com/frostnova721/animestream)
- **iOS and standalone build:** [sofikuw](https://github.com/sofikuw)
- **ASS subtitle rendering:** [jepsefan](https://github.com/jepsefan)

## License

Licensed under the **GNU General Public License v3.0**. See [LICENSE](LICENSE).

Divergent does not host, provide or distribute anime or manga content. It
accesses third-party sources and APIs chosen by the user, who is responsible for
complying with applicable laws, terms of service and copyright requirements.
