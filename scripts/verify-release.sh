#!/usr/bin/env bash
#
# Verify that a release tag is internally consistent before the build runs.
#
#   scripts/verify-release.sh v1.2.12
#
# Checks the tag is annotated, the tag matches pubspec.yaml, the changelog has
# the version, and the Fastlane changelog exists for that versionCode.
# build-android.yml and build-ios.yml run this for every v* tag.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

TAG="${1:-}"
if ! printf '%s' "$TAG" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "usage: scripts/verify-release.sh vX.Y.Z" >&2
  exit 2
fi
VERSION="${TAG#v}"

if [ "$(git cat-file -t "$TAG" 2>/dev/null || true)" != "tag" ]; then
  echo "$TAG is not an annotated tag; store tags are immutable release objects" >&2
  exit 1
fi

LINE="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -n1)"
PUBSPEC_VERSION="${LINE%%+*}"
CODE="${LINE##*+}"
if [ "$PUBSPEC_VERSION" != "$VERSION" ]; then
  echo "$TAG does not match pubspec.yaml version $LINE" >&2
  exit 1
fi
if ! printf '%s' "$CODE" | grep -Eq '^[0-9]+$'; then
  echo "pubspec.yaml has no +build number: $LINE" >&2
  exit 1
fi

if ! python3 scripts/changelog_section.py "$VERSION" >/dev/null 2>&1; then
  echo "changelog.md has no '## [$VERSION]' section" >&2
  exit 1
fi

CHANGELOG="fastlane/metadata/android/en-US/changelogs/$CODE.txt"
if [ ! -s "$CHANGELOG" ]; then
  echo "missing Fastlane changelog: $CHANGELOG" >&2
  exit 1
fi

# Flutter parses AndroidManifest.xml before Gradle does, and a malformed
# manifest fails the APK build with a message that names no line. Catch it here,
# where the release is still cheap to fix.
if ! python3 - <<'PY'
import sys
import xml.etree.ElementTree as ET

try:
    ET.parse('android/app/src/main/AndroidManifest.xml')
except ET.ParseError as error:
    print(f'android/app/src/main/AndroidManifest.xml is not well-formed: {error}', file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

echo "verified $TAG: version $VERSION, versionCode $CODE"
