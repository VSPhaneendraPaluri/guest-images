#!/usr/bin/env python3
"""List buildable platforms for the GitHub Actions discover/matrix job.

Scans configs/platforms/*.yml and prints a JSON array of platform names,
suitable for `fromJson()` in a workflow matrix. A platform file with
`draft: true` is skipped (used for configs that are specified but not yet
wired up to real buildroot/dts files).

Usage:
    python3 scripts/list_platforms.py
    python3 scripts/list_platforms.py --arch riscv64
"""
import argparse
import json
import pathlib
import sys

try:
    import yaml
except ImportError:
    sys.exit("PyYAML is required (apt: python3-yaml, pip: pyyaml)")

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
PLATFORMS_DIR = REPO_ROOT / "configs" / "platforms"


def load_platforms():
    platforms = []
    for path in sorted(PLATFORMS_DIR.glob("*.yml")):
        with open(path) as f:
            data = yaml.safe_load(f) or {}
        if data.get("draft"):
            continue
        name = data.get("name") or path.stem
        data["_path"] = str(path.relative_to(REPO_ROOT))
        data["name"] = name
        platforms.append(data)
    return platforms


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--arch", help="filter by architecture field")
    args = parser.parse_args()

    platforms = load_platforms()
    if args.arch:
        platforms = [p for p in platforms if p.get("architecture") == args.arch]

    print(json.dumps([p["name"] for p in platforms]))


if __name__ == "__main__":
    main()
