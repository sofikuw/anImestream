<div align="center">

<img src="lib/assets/icons/app_icon_mint.png" alt="Divergent" width="128" />

# Divergent

**Anime and manga, in one place.**

A fast, native client for streaming anime and reading manga, built with Flutter.

[![Flutter](https://img.shields.io/badge/Flutter-3.47.1-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Android](https://img.shields.io/badge/Android-API%2024%2B-3DDC84?logo=android&logoColor=white)](https://developer.android.com)
[![iOS](https://img.shields.io/badge/iOS-15%2B%20beta-000000?logo=apple&logoColor=white)](#platform-support)
[![License](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
[![Release](https://img.shields.io/github/v/release/sofikuw/anImestream?include_prereleases&label=release)](https://github.com/sofikuw/anImestream/releases)
[![Divergence](https://img.shields.io/badge/divergence-1.050775%25-8E44AD)](scripts/divergence.sh)

[Download](#installation) · [Features](#features) · [Platforms](#platform-support) · [Extensions](#extensions) · [Build](#building)

</div>

---

Divergent is a standalone build of [anImestream](https://github.com/frostnova721/animestream).
It tracks upstream's Dart source but ships under its own name, bundle ID and icon,
so it installs alongside the upstream app and keeps its own settings and library.

Everything below describes this build. Android is the primary target; iOS is a
beta that shares the same Flutter code, with the gaps listed in
[Platform support](#platform-support).

## Features

| | |
| --- | --- |
| **Discover** | Trending and popular anime, recommendations, trending and popular manga, recently updated and this season — in that order, so what is worth watching comes first. |
| **Stream** | Built-in sources and installable JavaScript extensions, with a modern player: subtitles, gestures, speed control, wakelock, picture-in-picture, and a floating mini player that keeps the episode playing while you browse. |
| **Read** | Manga chapters from built-in sources or extensions, with progress tracking and per-chapter downloads. Batch downloads run in parallel, just like anime episodes. |
| **Track** | AniList, MyAnimeList and Kitsu, including progress updates and alternate-ID sync. |
| **Offline** | Download anime episodes and manga chapters for offline use. |
| **Resume** | Continue watching and reading from the home screen, with or without an account. |
| **Personalise** | Light and dark themes, dynamic colour, title preferences, and a choice of two launcher icons from **Settings → App Icon**. |
| **Connect** | Optional Discord Rich Presence, and App Links for one-tap extension installs. |

### The mini player

The mini player is a real floating window, not a banner: drag it around, pinch to
resize, tap to return to the full player. A full-width window centres itself;
smaller sizes snap to the nearest side. Swipe it more than halfway off the screen
to hide it.

## Platform support

| Capability | Android | iOS (beta) |
| --- | :---: | :---: |
| Anime streaming | ✅ | ✅ |
| Manga reading and downloads | ✅ | ⚠️ |
| Search and discovery | ✅ | ✅ |
| AniList / MAL / Kitsu tracking | ✅ | ✅ |
| Episode and chapter downloads | ✅ | ⚠️ |
| Mini player and PiP | ✅ | ✅ |
| Launcher icon picker | ✅ | ✅ |
| Background downloads | ✅ | — |
| Android TV | ✅ | — |
| Desktop | — | — |

**Minimum version:** Android 7.0 (API 24). iOS builds target iOS 15+ and are
**unsigned** — sideload them with AltStore, Sideloadly or a similar tool; there
is no App Store build.

What does not work on iOS yet:

- **Background downloads.** The foreground service that keeps downloads alive
  after you leave the app is Android-only. On iOS a download pauses when the
  app is suspended and resumes when you come back.
- **All-files access / opening manga from a file intent.** Those use Android
  storage permissions and the `astrm`/file intents; imported manga must be
  opened from inside the app on iOS.
- **Android TV and desktop window PiP** are not applicable.

Everything else in the table is the same Flutter code on both platforms.

## Installation

Builds are published on the [GitHub Releases](https://github.com/sofikuw/anImestream/releases) page.

### Android

1. Open the latest release.
2. Download the universal APK, or the per-ABI APK matching your device
   (`arm64-v8a` for most modern phones).
3. Allow installation from your browser or file manager when prompted.

### iOS

1. Download the unsigned `.ipa` from the latest release.
2. Sideload it with AltStore, Sideloadly or a similar tool.

On a device that already has Divergent, **Settings → About → Download latest
IPA** fetches the newest build into the app's Documents folder, where the Files
app can reach it.

The app is not distributed through Google Play or the App Store. Release builds
may be marked as prereleases while a channel is being tested.

## Distribution

| Channel | Status |
| --- | --- |
| [GitHub Releases](https://github.com/sofikuw/anImestream/releases) | Available |
| F-Droid | Metadata in [`fdroid/`](fdroid/); submission in progress |
| IzzyOnDroid | Fastlane metadata ready; phone screenshots still required |

Store releases use immutable `vX.Y.Z` tags cut with
[`scripts/release.sh`](scripts/release.sh), which keeps `pubspec.yaml`, the
changelog, the Fastlane changelog and the F-Droid current-version fields in
step. The tag contract is in [docs/releasing.md](docs/releasing.md); the store
submission steps, signing key and readiness audit are in
[docs/distribution.md](docs/distribution.md).

## Requirements

| Tool | Version |
| --- | --- |
| Flutter | `3.47.1` (pinned in `.fvmrc` and CI) |
| Dart | `>=3.13.0` |
| Android | JDK 17, Android SDK with API 24+ |
| iOS | Xcode 16+, CocoaPods |

[FVM](https://fvm.app/) is optional. If it is installed, prefix Flutter commands
with `fvm`; otherwise use a matching Flutter SDK directly.

## Getting started

```bash
git clone https://github.com/sofikuw/anImestream.git
cd anImestream
git checkout divergent
flutter pub get
flutter run
```

Integrations that need build-time credentials read them from a JSON file passed
with `--dart-define-from-file`:

```bash
cp .env_example .env
# edit .env with your own values
flutter run --dart-define-from-file=.env
```

The app starts without this file; the affected integrations are simply
unavailable. Never commit `.env`.

## Building

```bash
# Universal APK
flutter build apk --release --dart-define-from-file=.env

# Smaller per-ABI APKs
flutter build apk --release --split-per-abi --dart-define-from-file=.env

# Google Play bundle
flutter build appbundle --release --dart-define-from-file=.env

# Unsigned iOS IPA inputs
flutter build ios --release --no-codesign
```

Outputs land in `build/app/outputs/flutter-apk/` and
`build/app/outputs/bundle/release/`. CI packages the iOS `.app` into an unsigned
`.ipa`.

Release installs require a consistent signing key. Without the keystore secrets,
CI generates a throwaway key, and the resulting APK cannot upgrade an existing
install.

## Configuration

Values are supplied at build time with `--dart-define` or
`--dart-define-from-file`:

| Key | Purpose |
| --- | --- |
| `KITSU_CLIENT_ID` | Optional Kitsu OAuth app client ID |
| `KITSU_CLIENT_SECRET` | Optional Kitsu OAuth app client secret |
| `COMMENTUM_API_URL` | Commentum comments backend |
| `DISCORD_APP_ID` | Discord Rich Presence application ID |

For GitHub Actions, provide them as repository secrets:
`KITSU_CLIENT_ID`, `KITSU_CLIENT_SECRET`, `COMMENTUM_API_URL`, `DISCORD_APP_ID`.

Android release signing additionally uses `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` and `ANDROID_STORE_PASSWORD`.

## Extensions

Anime and manga providers are installable at runtime from versioned HTTPS
catalogs, through **Settings → Manage Providers**.

An extension is a catalog entry plus a JavaScript module:

- catalogs use the native `{ "schemaVersion": 1, "providers": [...] }` shape;
- each provider declares `identifier`, `version`, `contentTypes`, an
  `entrypointSha256` digest and an `allowedHosts` allowlist;
- code is verified against its digest and runs in an isolated JavaScript
  runtime with HTTPS-only, host-restricted network access.

Default catalog: `https://animestream-extensions.val.run/index.json`

The full format is documented in
[docs/provider-repository-format.md](docs/provider-repository-format.md).

> **Only anImestream's own manifest format is supported.** Tachiyomi, MangaYomi,
> Aniyomi and Mihon extensions are Kotlin APKs that require `DexClassLoader` and
> their own extension API; they cannot run here. There is no bridge.

Only install catalogs and providers you trust: extensions execute third-party
code inside the app. Extensions never receive app cookies, sessions or
filesystem access.

## Branches and builds

The repository keeps two installable identities on the same Dart source:

| | `divergent` (default) | `master` |
| --- | --- | --- |
| Purpose | Standalone build | Upstream-tracking build |
| Display name | `Divergent` | `anImestream` |
| Application ID | `divergent.sofikuw.anImestream` | `app.animestream` |

Because the identities differ, both builds can be installed side by side.

The identity is applied to the working tree at build time rather than committed:

```bash
bash branches/apply-identity.sh divergent
```

The script is idempotent. See [branches/README.md](branches/README.md) for the
descriptor schema.

## Continuous integration

| Workflow | Runner | Trigger tags | Artifacts |
| --- | --- | --- | --- |
| `Build and Release Android` | Ubuntu | `android-v*`, `divergent-android-v*` | Universal and per-ABI APKs |
| `Build and Release iOS` | macOS | `v*`, `divergent-v*` | Unsigned IPA |

Both can also be dispatched manually from **Actions → Run workflow**, choosing
the branch, release channel (`stable`, `prerelease`, `beta`, `alpha`), an
optional existing tag, and whether to create a GitHub Release.

Each version and channel owns **one rolling tag** —
`divergent-android-v1.2.8-beta`, `divergent-ios-v1.2.8-beta` — so a rebuild
replaces that release and its assets instead of piling up a new release per
build. The release title carries a three-digit build serial
(`Divergent 1.2.8 · beta #012`) so the newest build is still obvious. Each
release body is generated from the commit subjects since the previous tag,
grouped into **Added**, **Changed**, **Fixed**, **Removed** and **Other**, and
opens with the divergence meter.

## Project structure

```text
lib/
  core/       networking, storage, authentication, databases, providers
  ui/         pages, widgets, themes and view models
android/      Android platform project
ios/          iOS platform project
packages/     vendored packages (including the BetterPlayer fork)
branches/     per-branch identity descriptors and apply script
docs/         provider repository documentation
```

## Development

```bash
flutter pub get
flutter analyze
flutter test
```

Keep pull requests focused. Run `flutter analyze` and `flutter test` before
opening one, and describe any platform-specific behaviour you could not verify.
Release history lives in [changelog.md](changelog.md).

## Credits

- **Original project:** [FrostNova / frostnova721](https://github.com/frostnova721/animestream)
- **iOS and standalone build:** [sofikuw](https://github.com/sofikuw)
- **ASS subtitle rendering:** [jepsefan](https://github.com/jepsefan) — the
  `assrender` Android native library and integration reference behind native
  hardware-accelerated ASS subtitle rendering.

Built with Flutter and community provider extensions. Thanks to their
maintainers.

## License

Licensed under the **GNU General Public License v3.0**. See [LICENSE](LICENSE).

## Disclaimer

Divergent does not host, provide or distribute anime or manga content. It
accesses third-party sources and APIs chosen by the user. Users are responsible
for complying with applicable laws, terms of service and copyright
requirements.
