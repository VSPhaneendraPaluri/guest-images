#!/usr/bin/env python3
"""Checks out/<platform>/manifest.json exists, is well-formed, and that its
recorded sha256 for every artifact matches the artifact actually on disk
(catches a manifest written against stale artifacts).

Usage: check_manifest.py <platform-name>
"""
import hashlib
import json
import pathlib
import sys


def sha256_of(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    platform_name = sys.argv[1]
    repo_root = pathlib.Path(__file__).resolve().parent.parent
    out_dir = repo_root / "out" / platform_name
    manifest_path = out_dir / "manifest.json"

    if not manifest_path.exists():
        sys.exit(f"missing manifest: {manifest_path}")

    with open(manifest_path) as f:
        manifest = json.load(f)

    if manifest.get("schema_version") != 1:
        sys.exit(f"unexpected manifest schema_version: {manifest.get('schema_version')}")

    problems = []
    for entry in manifest.get("artifacts", []):
        path = out_dir / entry["file"]
        if not path.exists():
            problems.append(f"manifest references missing file: {entry['file']}")
            continue
        actual = sha256_of(path)
        if actual != entry["sha256"]:
            problems.append(
                f"sha256 mismatch for {entry['file']}: "
                f"manifest={entry['sha256']} actual={actual}"
            )

    if problems:
        sys.exit("manifest check failed:\n  " + "\n  ".join(problems))

    print(f"manifest OK ({len(manifest.get('artifacts', []))} artifacts verified)")


if __name__ == "__main__":
    main()
