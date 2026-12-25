#!/usr/bin/env python3
"""Entry point the CI workflow calls after a platform build: checks
artifact layout, manifest consistency, and (where feasible) DTB sanity.
Deeper per-concern checks live in check_image_layout.py / check_dtb.py /
check_manifest.py; this just runs all of them for one platform.

Usage: check_platform.py <platform-name>
(expects out/<platform-name>/ to already exist, as build_platform.sh leaves it)
"""
import pathlib
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent


def main():
    platform = sys.argv[1]
    workspace = pathlib.Path(__file__).resolve().parent.parent
    out_dir = workspace / "out" / platform
    if not out_dir.is_dir():
        sys.exit(f"no such output directory: {out_dir}")

    checks = [
        ["check_image_layout.py", platform],
        ["check_manifest.py", platform],
        ["check_dtb.py", platform],
    ]
    for check, *args in checks:
        script = pathlib.Path(__file__).resolve().parent / check
        print(f"--- running {check} ---")
        subprocess.run([sys.executable, str(script), *args], check=True)

    print(f"All checks passed for {platform}")


if __name__ == "__main__":
    main()
