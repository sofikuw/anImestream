#!/usr/bin/env python3
"""Print the changelog body for one version.

Used by scripts/release.sh and scripts/verify-release.sh so the tag message,
the Fastlane changelog and the release notes all come from `changelog.md`
instead of being retyped.

    python3 scripts/changelog_section.py 1.2.12
    python3 scripts/changelog_section.py 1.2.12 --plain --limit 500
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHANGELOG = ROOT / "changelog.md"

HEADING = re.compile(r"^## \[(?P<version>[^\]]+)\]")


def section(version: str) -> str:
    text = CHANGELOG.read_text(encoding="utf-8")
    lines = text.splitlines()
    start = None
    for index, line in enumerate(lines):
        match = HEADING.match(line)
        if match and match.group("version") == version:
            start = index + 1
            continue
        if start is not None and HEADING.match(line):
            return "\n".join(lines[start:index]).strip()
    if start is None:
        raise SystemExit(f"changelog.md has no '## [{version}]' section")
    return "\n".join(lines[start:]).strip()


def plain(markdown: str, limit: int) -> str:
    """Reduce the curated changelog to Fastlane's plain-ASCII 500-byte budget."""
    text = re.sub(r"^#{1,6}\s*", "", markdown, flags=re.M)
    text = re.sub(r"\*\*(.+?)\*\*", r"\1", text)
    text = re.sub(r"`(.+?)`", r"\1", text)
    text = re.sub(r"\[(.+?)\]\(.+?\)", r"\1", text)
    text = re.sub(r"[ \t]+", " ", text)
    text = re.sub(r"\n{3,}", "\n\n", text).strip()

    # Drop to whole lines before hard-cutting, so a changelog never ends mid-word.
    lines: list[str] = []
    used = 0
    for line in text.splitlines():
        candidate = len(line.encode("utf-8")) + (1 if lines else 0)
        if used + candidate > limit - 4:
            break
        lines.append(line)
        used += candidate
    body = "\n".join(lines).strip()
    if body != text:
        body += "\n..."
    encoded = body.encode("ascii", "replace")
    return encoded[:limit].decode("ascii")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("version")
    parser.add_argument("--plain", action="store_true")
    parser.add_argument("--limit", type=int, default=500)
    args = parser.parse_args()

    body = section(args.version)
    if args.plain:
        body = plain(body, args.limit)
    print(body)


if __name__ == "__main__":
    main()
