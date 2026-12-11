# AGENTS.md

## Android builds (fork: divergent)

- `.github/workflows/build-android.yml` runs on `workflow_dispatch` and on `v*`, `android-v*` and `divergent-android-v*` tags. Pushing a branch does not build. A `v*` tag is a store release (see Versioning); the prefixed tags are the rolling channels.
- Always dispatch with `release_channel: beta`. These builds are prereleases; `stable` creates a full GitHub release that then has to be flipped to prerelease by hand. Store releases come from `scripts/release.sh`, not a dispatch.
- Dispatch, expect HTTP 204, then poll the run:

  ```bash
  curl -s -o /dev/null -w "%{http_code}\n" -X POST \
    -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
    https://api.github.com/repos/sofikuw/anImestream/actions/workflows/build-android.yml/dispatches \
    -d '{"ref":"divergent","inputs":{"branch":"divergent","release_channel":"beta","tag_name":"","create_release":true,"regenerate_icons":true}}'
  ```

  Tags are `<branch>-android-v<version>-<channel>.<build>`, where `<build>` is a three-digit serial per version and channel (`#001`, `#002`, ...), not a random hash. The release title uses the `#build` form, e.g. `Divergent 1.2.7 · beta #001`.

## iOS builds (fork: divergent)

- `.github/workflows/build-ios.yml` uses the same dispatch inputs and beta channel. Its tags are `<branch>-ios-v<version>-<channel>.<build>` with the same three-digit serial, and the release title is `Divergent <version> · <channel> #<build> (iOS)`.
- Never use random hex suffixes for either platform: the build serial and the `#NNN` title are the contract.
- Both channel release bodies are generated from commit subjects into **Added**, **Changed**, **Fixed**, **Removed** and **Other**, and open with the divergence meter. A store release body is the curated `## [X.Y.Z]` changelog instead. Never turn on GitHub's `generate_release_notes` for the fork; it produces an empty body and attributes commits to upstream.

## Project rules

1. **Version bumps require at least 5 changes.** Do not bump `version:` unless the same release adds, removes or changes at least 5 user-facing things.
2. **Write the smallest code that works.** Prefer ~10 lines over ~50; no speculative abstraction.
3. **Delete failed ideas entirely.** If an approach does not work, remove its code completely instead of leaving it disabled, commented out, or unwired.

## Versioning

- `version: X.Y.Z+N` in `pubspec.yaml` is the single source of truth. `X.Y.Z` is `versionName` and the store tag (`v1.2.12`); `+N` is `versionCode` and must increase for every release.
- Cut a store release with `scripts/release.sh X.Y.Z` from a clean `divergent` tree. It bumps the version, writes the Fastlane changelog for the new versionCode, updates the F-Droid metadata, commits, and creates and pushes the annotated `vX.Y.Z` tag. See `docs/releasing.md`.
- `v*` tags are immutable. The prefixed `divergent-android-v...` / `divergent-ios-v...` tags are rolling CI channels, not store releases.
- For `v*`, the Android workflow passes the pubspec `+N` as `--build-number` (never the run number), so F-Droid's source build and IzzyOnDroid's APK share a versionCode.
- Store release notes come from the `## [X.Y.Z]` section of `changelog.md`; channel releases are generated from commit subjects, so commits must keep the Conventional Commit prefix (`feat:`, `fix:`, `refactor:`, ...).
- Every release body opens with the divergence meter from `scripts/divergence.sh` (`1.<lines moved since the fork point>`), and the same value is written into the README badge. Never hardcode it in the notes or the badge; both must be computed at build time.

## Environment

- No Dart/Flutter SDK in this workspace. Verify Dart edits with `tree-sitter` + `tree_sitter_dart` (0 `ERROR` / `is_missing` nodes); a real build is the only full check.
