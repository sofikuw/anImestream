# Distribution

Divergent is distributed through GitHub Releases only. Releases are cut from a
`vX.Y.Z` tag on `divergent`. See `docs/releasing.md` for the tag contract and
`scripts/release.sh` for the version bump.

## Identity

| Field | Value |
| --- | --- |
| Display name | `Divergent` |
| applicationId | `divergent.sofikuw.anImestream` |
| License | GPL-3.0-only (`LICENSE`) |
| Source | https://github.com/sofikuw/anImestream |
| Branch / tag | `divergent` / `vX.Y.Z` |
| minSdk / targetSdk | 24 / 35 |

The label, applicationId and mint icon/splash are committed on `divergent`, so
`flutter build apk --release` on a tag is already the release build.

## GitHub Releases

1. Add the `## [X.Y.Z] - YYYY-MM-DD` section to `changelog.md`.
2. Run `scripts/release.sh X.Y.Z` from a clean `divergent` tree.
3. The pushed tag triggers `build-android.yml`, which verifies the tag and
   publishes the stable GitHub Release with the universal and split APKs.

The release APK is signed with the permanent key, not the throwaway fallback.
Set the repository secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`, `ANDROID_STORE_PASSWORD`. A `v*` tag fails the build if
`ANDROID_KEYSTORE_BASE64` is missing.

## Obtainium

[Obtainium](https://github.com/ImranR98/Obtainium) installs and updates apps
directly from GitHub Releases. It needs no submission and uses the same APK we
publish.

Add this as the source URL in Obtainium:

```text
https://github.com/sofikuw/anImestream
```

## Signing key

Create the release key once and keep it safe:

```bash
keytool -genkeypair -v -keystore divergent-release.jks \
  -alias divergent -keyalg RSA -keysize 4096 -validity 10000
base64 -w0 divergent-release.jks   # into ANDROID_KEYSTORE_BASE64
keytool -list -v -keystore divergent-release.jks -alias divergent | grep SHA256
```

- Never commit the keystore or `key.properties`.
- The GitHub workflow falls back to a throwaway key for channel builds only. A
  `vX.Y.Z` tag **fails the build** when `ANDROID_KEYSTORE_BASE64` is missing,
  because an APK signed with a per-run key can never be upgraded.

## iOS

There is no store listing on iOS. `build-ios.yml` publishes an unsigned IPA, and
the user signs it with their own identity. [`ios-distribution.md`](ios-distribution.md)
covers the channels that work (TestFlight, Ad Hoc, AltStore/SideStore) and why
certificate-and-DNS install services do not.

## Linux (arm64)

`.github/workflows/build-linux.yml` publishes a
`Divergent <version> · <channel> (Linux arm64)` release containing a `.deb`, a
portable `-linux-arm64.tar.gz` and their `.sha256` files. Tags are
`divergent-linux-v<version>-<channel>` (`linux-v…` for `master`), matching the
iOS channel tags.

**No arm64 Linux Flutter SDK archive exists.** `releases_linux.json` publishes
a single x64 tarball per version (`dart_sdk_arch: x64`), and every arm64-named
path 404s. The SDK bootstrap (`update_dart_sdk.sh`) does map `aarch64` to
`dart-sdk-linux-arm64.zip` and the engine publishes `linux-arm64/artifacts.zip`,
so the job clones the SDK on `ubuntu-24.04-arm` and lets it bootstrap itself.
Cross-building from x64 is not an option because `flutter build linux` takes its
target platform from `HostPlatform`.

**`linux/` is generated, not committed.** The build runs
`flutter create --platforms=linux`, then patches `APPLICATION_ID`, `BINARY_NAME`
and the window title from `branches/<branch>/identity.env`.

**Runtime packages are the user's.** The `.deb` declares them; the tarball does
not:

```sh
sudo apt install libgtk-3-0 libsecret-1-0 libass9 libwebkit2gtk-4.1-0 libsqlite3-0 xdg-user-dirs
```

`xdg-user-dirs` is required: without the `xdg-user-dir` binary, `path_provider`
cannot resolve the documents directory and `Hive.initFlutter` throws before
`runApp()` (a window opens and nothing renders).

## Checklist

- [ ] `changelog.md` has the new `## [X.Y.Z]` section.
- [ ] `scripts/release.sh X.Y.Z` ran from a clean `divergent` tree.
- [ ] GitHub Release is stable and contains the APKs.
- [ ] APK `versionCode` equals `pubspec.yaml` `+N`.
- [ ] `ANDROID_KEYSTORE_BASE64` set (a `v*` tag fails without it).
