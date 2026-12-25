#!/usr/bin/env python3
"""Checks that every artifact a platform's YAML says to expect actually
exists in out/<platform>/ and is non-empty.

TODO (per expectations/images.txt's REPOSITORY RULES): also validate ELF
entry points/load segments and that the initramfs contains /init or a valid
inittab. Those need real ELF/cpio parsing, left for a follow-up.

Usage: check_image_layout.py <platform-name>
"""
import pathlib
import sys

try:
    import yaml
except ImportError:
    sys.exit("PyYAML is required (apt: python3-yaml, pip: pyyaml)")

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent


def main():
    platform_name = sys.argv[1]
    out_dir = REPO_ROOT / "out" / platform_name

    with open(REPO_ROOT / "configs" / "platforms" / f"{platform_name}.yml") as f:
        platform = yaml.safe_load(f)

    problems = []
    for name in platform["artifacts"]:
        path = out_dir / name
        if not path.exists():
            problems.append(f"missing: {name}")
        elif path.stat().st_size == 0:
            problems.append(f"empty: {name}")

    if problems:
        sys.exit("image layout check failed:\n  " + "\n  ".join(problems))

    print(f"image layout OK ({len(platform['artifacts'])} artifacts present)")


if __name__ == "__main__":
    main()
