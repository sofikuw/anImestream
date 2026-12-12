# Releasing and the tag contract

Divergent has **one canonical version** and **two kinds of tag**.

| | Release | CI channel |
| --- | --- | --- |
| Tag | `v1.2.12` | `divergent-android-v1.2.12-beta` |
| Branch | `divergent` | `divergent` |
| Platform | Android (APKs) | Android or iOS |
| Mutable | **no** | yes (rolling) |
| Released as | stable GitHub Release | prerelease |
| Read by | `build-android.yml` / release consumers | the in-app updater |
| APK versionCode | `+16` from `pubspec.yaml` | the CI serial |

The `v*` tag is the immutable release tag. Treat it as immutable: never delete
it, never move it, never retag a fixed build. If a release is wrong, cut the
next patch.

A `v*` tag triggers **only** `build-android.yml`. One tag must produce one
GitHub Release, and the Android workflow owns its body and assets. iOS keeps its
own `divergent-ios-*` channel tags; dispatch `build-ios.yml` with
`tag_name: vX.Y.Z` if you need an IPA from a store commit (it uploads a workflow
artifact and does not touch the release).

## The version

`pubspec.yaml` carries the single source of truth:

```yaml
version: 1.2.12+16
#        ^name  ^versionCode
```

- `1.2.12` is `versionName` and the tag body (`v1.2.12`).
- `16` is `versionCode`. It must increase for every release that reaches a
  device. The workflow never overrides it with a run number for `v*` tags.
- A release that reuses a versionCode is a release that cannot upgrade an
  existing install.

## Cutting a release

1. Add the user-facing changes to `changelog.md` under a new
   `## [X.Y.Z] - YYYY-MM-DD` heading. The tag message, the Fastlane changelog
   and the GitHub release body are all generated from this section.
2. Commit everything.
3. From a clean `divergent` working tree:

   ```bash
   scripts/release.sh 1.2.13
   # or: scripts/release.sh patch
   # or, to tag the version already in pubspec.yaml:
   scripts/release.sh --current
   ```

The script:

- refuses a dirty tree, the wrong branch, a non-increasing version, a missing
  changelog section and an existing tag;
- bumps `pubspec.yaml` to `X.Y.Z+(N+1)`;
- writes `fastlane/metadata/android/en-US/changelogs/<N+1>.txt` (plain text,
  500-byte budget);
- commits `chore(release): X.Y.Z+N`;
- creates an **annotated** `vX.Y.Z` tag whose message is the changelog section;
- pushes the branch and the tag.

Pushing the tag triggers `build-android.yml`. The Android workflow verifies the
tag against the changelog and Fastlane before building, then publishes a stable
GitHub Release with the universal and split APKs.

Use `--dry-run` to see the plan and `--no-push` to inspect the local tag first.

## What CI does with a `v*` tag

- Resolves the rebuild identity to `divergent`.
- Asserts the tag is exactly `v<version from pubspec.yaml>`.
- Runs `scripts/verify-release.sh`: annotated tag, matching changelog, matching
  Fastlane changelog.
- Passes the **pubspec** `+N` as `--build-number`.
- Creates the GitHub Release with the curated changelog as the body.
- Does not move the tag and does not overwrite the release assets on a rerun.

The prefixed channel tags still exist for prerelease testing. They keep their
rolling behaviour and their CI serial; they are not release tags.

A `vX.Y.Z` release build (`BUILD_TAG=vX.Y.Z`) deliberately skips the in-app
updater, because a differently signed APK cannot be installed over it. GitHub
users who install that APK and still want update prompts need a channel build at
the same commit:

```bash
gh workflow run build-android.yml -f branch=divergent -f release_channel=stable
```

That publishes `divergent-android-vX.Y.Z-stable`, which the updater recognises.

## First release

If `1.2.12+16` is the version you want to publish:

```bash
scripts/release.sh --current
```

## Why not `git tag -f`?

A force-moved tag breaks every downstream consumer at once: anyone who already
fetched the tag has a different object with the same name, and the release
assets no longer match the commit the tag names. The workflow only force-moves
the rolling channel tags; `v*` is verified and left alone.
