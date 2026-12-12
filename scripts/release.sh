#!/usr/bin/env bash
#
# Cut a store release of Divergent.
#
#   scripts/release.sh 1.2.13        # bump pubspec + N, tag v1.2.13, push
#   scripts/release.sh patch         # same, patch-bumped
#   scripts/release.sh --current     # tag the version already in pubspec.yaml
#   scripts/release.sh --dry-run 1.2.13
#
# The version, the GitHub tag, the Fastlane changelog for the app's versionCode
# and the F-Droid "current version" fields all move together here. That is the
# point: F-Droid and IzzyOnDroid read those from the tag, so a hand-edited
# version that disagrees with the tag is a store update that never arrives.
#
# This script does not build. Pushing the tag triggers build-android.yml (and
# build-ios.yml); the resulting GitHub Release is what IzzyOnDroid consumes and
# what F-Droid's UpdateCheckMode: Tags picks up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

RELEASE_BRANCH="${RELEASE_BRANCH:-divergent}"
FDROID_META="fdroid/divergent.sofikuw.anImestream.yml"
FASTLANE_CHANGELOGS="fastlane/metadata/android/en-US/changelogs"

DRY_RUN=false
DO_PUSH=true
USE_CURRENT=false

usage() {
  cat <<'EOF'
usage: scripts/release.sh [--dry-run] [--no-push] [--current] <X.Y.Z|major|minor|patch>

  --dry-run   validate and print the plan, write nothing
  --no-push   commit and tag locally, do not push
  --current   tag the version already in pubspec.yaml (no bump)
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --no-push) DO_PUSH=false; shift ;;
    --current) USE_CURRENT=true; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "unknown option: $1" >&2; usage; exit 2 ;;
    *) break ;;
  esac
done

TARGET="${1:-}"

read_version() {
  sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -n1
}

CURRENT_LINE="$(read_version)"
CURRENT_VERSION="${CURRENT_LINE%%+*}"
CURRENT_CODE="${CURRENT_LINE##*+}"

if ! printf '%s' "$CURRENT_VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "pubspec.yaml version is not X.Y.Z+N: $CURRENT_LINE" >&2
  exit 1
fi
if ! printf '%s' "$CURRENT_CODE" | grep -Eq '^[0-9]+$'; then
  echo "pubspec.yaml has no +build number: $CURRENT_LINE" >&2
  exit 1
fi

if [ "$(git rev-parse --abbrev-ref HEAD)" != "$RELEASE_BRANCH" ]; then
  echo "release from $RELEASE_BRANCH, not $(git rev-parse --abbrev-ref HEAD)" >&2
  exit 1
fi
if [ "$DRY_RUN" = false ] && [ -n "$(git status --porcelain)" ]; then
  echo "working tree is dirty; commit or stash first:" >&2
  git status --short >&2
  exit 1
fi

if [ "$USE_CURRENT" = true ]; then
  VERSION="$CURRENT_VERSION"
  CODE="$CURRENT_CODE"
else
  if [ -z "$TARGET" ]; then
    usage >&2
    exit 2
  fi

  case "$TARGET" in
    major|minor|patch)
      VERSION="$(python3 - "$CURRENT_VERSION" "$TARGET" <<'PY'
import sys
major, minor, patch = (int(x) for x in sys.argv[1].split('.'))
part = sys.argv[2]
if part == 'major':
    major, minor, patch = major + 1, 0, 0
elif part == 'minor':
    minor, patch = minor + 1, 0
else:
    patch += 1
print(f"{major}.{minor}.{patch}")
PY
)"
      ;;
    *)
      VERSION="$TARGET"
      ;;
  esac

  if ! printf '%s' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "not a version: $VERSION" >&2
    exit 2
  fi
  if ! python3 - "$VERSION" "$CURRENT_VERSION" <<'PY'
import sys
new = [int(x) for x in sys.argv[1].split('.')]
old = [int(x) for x in sys.argv[2].split('.')]
raise SystemExit(0 if new > old else 1)
PY
  then
    echo "$VERSION is not greater than the current $CURRENT_VERSION" >&2
    exit 1
  fi
  CODE=$((CURRENT_CODE + 1))
fi

TAG="v$VERSION"

if ! python3 scripts/changelog_section.py "$VERSION" >/dev/null 2>&1; then
  echo "changelog.md has no '## [$VERSION]' section." >&2
  echo "Add the section first: the tag message, Fastlane changelog and store notes are built from it." >&2
  exit 1
fi

if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "tag $TAG already exists; tags are immutable" >&2
  exit 1
fi

echo "branch:  $RELEASE_BRANCH"
echo "version: $VERSION (+$CODE)"
echo "tag:     $TAG"
echo

if [ "$DRY_RUN" = true ]; then
  if [ "$USE_CURRENT" = false ]; then
    echo "dry run: would update pubspec.yaml to $VERSION+$CODE"
  fi
  echo "dry run: would refresh $FDROID_META and $FASTLANE_CHANGELOGS/$CODE.txt"
  echo "dry run: would commit 'chore(release): $VERSION+$CODE' if anything changed and tag $TAG"
  [ "$DO_PUSH" = true ] && echo "dry run: would push HEAD:$RELEASE_BRANCH and $TAG"
  exit 0
fi

if [ "$USE_CURRENT" = false ]; then
  python3 - "$VERSION" "$CODE" <<'PY'
import pathlib
import re
import sys

version, code = sys.argv[1], sys.argv[2]
path = pathlib.Path('pubspec.yaml')
text = path.read_text(encoding='utf-8')
updated, count = re.subn(
    r'^version:\s*[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+[^\n]*$',
    f'version: {version}+{code}',
    text,
    count=1,
    flags=re.M,
)
if count != 1:
    raise SystemExit('could not find the version: X.Y.Z+N line in pubspec.yaml')
path.write_text(updated, encoding='utf-8')
PY
  echo "pubspec.yaml -> $VERSION+$CODE"
fi

python3 - "$FDROID_META" "$VERSION" "$CODE" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
if not path.exists():
    print(f"{path} not found; skipping F-Droid current-version update")
    raise SystemExit(0)
text = path.read_text(encoding='utf-8')
text, changed_v = re.subn(r'^CurrentVersion:.*$', f'CurrentVersion: {sys.argv[2]}', text, flags=re.M)
text, changed_c = re.subn(r'^CurrentVersionCode:.*$', f'CurrentVersionCode: {sys.argv[3]}', text, flags=re.M)
if not changed_v or not changed_c:
    raise SystemExit(f'{path} is missing CurrentVersion/CurrentVersionCode')
path.write_text(text, encoding='utf-8')
print(f"{path} -> {sys.argv[2]} / {sys.argv[3]}")
PY

mkdir -p "$FASTLANE_CHANGELOGS"
python3 scripts/changelog_section.py "$VERSION" --plain --limit 500 \
  >"$FASTLANE_CHANGELOGS/$CODE.txt"
echo "$FASTLANE_CHANGELOGS/$CODE.txt"

if [ -n "$(git status --porcelain)" ]; then
  git add pubspec.yaml "$FDROID_META" "$FASTLANE_CHANGELOGS/$CODE.txt"
  git commit -m "chore(release): $VERSION+$CODE"
fi

TAG_MESSAGE="$(mktemp)"
{
  echo "Divergent $VERSION"
  echo
  python3 scripts/changelog_section.py "$VERSION"
} >"$TAG_MESSAGE"
git tag -a "$TAG" -F "$TAG_MESSAGE"
rm -f "$TAG_MESSAGE"
echo "tagged $TAG"

# A tag is only worth pushing if the tree can build. verify-release.sh is the
# same gate CI runs; failing here leaves a tag that was never published.
if ! scripts/verify-release.sh "$TAG"; then
  git tag -d "$TAG" >/dev/null
  echo "release aborted; $TAG was created locally and removed again" >&2
  exit 1
fi

if [ "$DO_PUSH" = true ]; then
  git push origin "HEAD:refs/heads/$RELEASE_BRANCH"
  git push origin "refs/tags/$TAG"
  echo "pushed $RELEASE_BRANCH and $TAG; the workflows now build the store APKs"
else
  echo "not pushed; run: git push origin $RELEASE_BRANCH $TAG"
fi
