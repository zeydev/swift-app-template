#!/usr/bin/env python3
"""Rename this template for a new app in one pass.

    python3 tools/rename.py --name MyApp --bundle-id com.you.myapp --dry-run
    python3 tools/rename.py --name MyApp --bundle-id com.you.myapp --display-name "My App"

Rewrites the product name, bundle ids (including a `.widget` suffix if present),
the URL scheme and the display name in every text file, then verifies that no old
value survives. An App Group id written as `group.<bundle id>` is rewritten by the
same bundle id rule.

Refuses to run on a dirty working tree unless --force is passed, so a bad rename
can be reviewed with `git diff` or thrown away with `git checkout .`.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

OLD_NAME = "AppTemplate"
OLD_BUNDLE = "com.example.apptemplate"
OLD_SCHEME = "myapp"

TEXT_SUFFIXES = {
    ".swift", ".md", ".yml", ".yaml", ".plist", ".xcconfig", ".json", ".ts",
    ".sql", ".py", ".html", ".txt", ".toml", ".entitlements", ".xcprivacy",
}
TEXT_NAMES = {".gitignore", "Package.swift", "Dockerfile", "README"}

SKIP_DIRS = {".git", ".build", "DerivedData", "node_modules", "build", "xcuserdata"}
SKIP_FILES = {Path(__file__).resolve()}


def is_text_file(path: Path) -> bool:
    return path.suffix in TEXT_SUFFIXES or path.name in TEXT_NAMES


def validate(args) -> str | None:
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", args.name):
        return "--name must start with a letter and contain only letters and digits"
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]+", args.bundle_id):
        return "--bundle-id must look like com.example.myapp"
    if args.bundle_id.lower().startswith("com.example."):
        return "--bundle-id still uses the example prefix"
    scheme = args.scheme or args.name.lower()
    if not re.fullmatch(r"[a-z][a-z0-9+.-]*", scheme):
        return "--scheme must be a lowercase URL scheme, for example myapp"
    return None


def working_tree_is_dirty() -> bool:
    try:
        out = subprocess.run(
            ["git", "status", "--porcelain"],
            cwd=ROOT, capture_output=True, text=True, timeout=20,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    return bool(out.stdout.strip())


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--name", required=True, help="product name, no spaces, for example MyApp")
    parser.add_argument("--bundle-id", required=True, help="new bundle id, for example com.you.myapp")
    parser.add_argument("--display-name", help="App Store display name, defaults to --name")
    parser.add_argument("--scheme", help="URL scheme, defaults to the lowercase --name")
    parser.add_argument("--force", action="store_true", help="run even with uncommitted changes")
    parser.add_argument("--dry-run", action="store_true", help="report changes, write nothing")
    args = parser.parse_args()

    problem = validate(args)
    if problem:
        print(f"error: {problem}", file=sys.stderr)
        return 2
    if working_tree_is_dirty() and not args.force:
        print("error: working tree is dirty. Commit or stash first, or pass --force.", file=sys.stderr)
        return 2

    scheme = args.scheme or args.name.lower()
    display = args.display_name or args.name

    # Order matters: the bundle id first, so group.com.example.apptemplate and
    # com.example.apptemplate.widget are rewritten by the same rule.
    rules = [
        (re.compile(re.escape(OLD_BUNDLE)), args.bundle_id),
        (re.compile(rf"\b{OLD_NAME}\b"), args.name),
        (re.compile(rf"\b{OLD_SCHEME}\b"), scheme),
    ]

    changed: dict[str, int] = {}
    total = 0
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file() or path in SKIP_FILES:
            continue
        if any(part in SKIP_DIRS for part in path.relative_to(ROOT).parts):
            continue
        if not is_text_file(path):
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue

        new = text
        hits = 0
        for pattern, replacement in rules:
            new, count = pattern.subn(replacement, new)
            hits += count
        # The display name is independent of the product name.
        if display != args.name:
            new, count = re.subn(
                rf"(CFBundleDisplayName:\s*){re.escape(args.name)}",
                rf"\g<1>{display}",
                new,
            )
            if count == 0:
                new, count = re.subn(
                    rf"(<key>CFBundleDisplayName</key>\s*<string>){re.escape(args.name)}",
                    rf"\g<1>{display}",
                    new,
                )
            hits += count
        # XcodeGen's default prefix should not keep saying com.example.
        prefix = args.bundle_id.rsplit(".", 1)[0]
        new, count = re.subn(r"bundleIdPrefix:\s*\S+", f"bundleIdPrefix: {prefix}", new)
        hits += count
        if hits == 0:
            continue

        changed[str(path.relative_to(ROOT))] = hits
        total += hits
        if not args.dry_run:
            path.write_bytes(new.encode("utf-8"))

    for name, hits in changed.items():
        print(f"{'would change' if args.dry_run else 'changed'} {name} ({hits})")
    print(f"\n{total} replacement(s) in {len(changed)} file(s)")

    if args.dry_run:
        return 0

    leftovers = []
    check = [OLD_BUNDLE, scheme if scheme == OLD_SCHEME else "", OLD_NAME]
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file() or path in SKIP_FILES or not is_text_file(path):
            continue
        if any(part in SKIP_DIRS for part in path.relative_to(ROOT).parts):
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        for token in filter(None, check):
            if re.search(rf"\b{re.escape(token)}\b", text):
                leftovers.append(f"{path.relative_to(ROOT)} still contains {token!r}")

    if leftovers:
        print("\nThese still mention a template value:", file=sys.stderr)
        for line in leftovers:
            print(f"  {line}", file=sys.stderr)
        return 1

    print("\nNo template values left. Next: regenerate the project, sign in Xcode, and register any capabilities you use in the developer portal.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
