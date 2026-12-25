#!/usr/bin/env bash
# Verify a platform's build output before it's uploaded / released.
#
# This is a first pass covering the easy, high-value checks from
# expectations/images.txt's REPOSITORY RULES section (presence + no
# host-only absolute paths). The harder checks it lists (ELF entry/segment
# validation, DTB memory-node cross-check against the platform YAML,
# initramfs /init presence) are left as TODOs in tests/, since they need
# real ELF/DTB parsing rather than shell plumbing.
#
# Usage: verify_artifacts.sh <platform-name> <out-dir>
set -euo pipefail

PLATFORM="${1:?usage: verify_artifacts.sh <platform-name> <out-dir>}"
OUT_DIR="${2:?usage: verify_artifacts.sh <platform-name> <out-dir>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Verifying artifacts for $PLATFORM in $OUT_DIR ..."

EXPECTED="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get artifacts)"
echo "$EXPECTED" | python3 -c '
import json, sys, pathlib
expected = json.load(sys.stdin)
out_dir = pathlib.Path(sys.argv[1])
missing = [f for f in expected if not (out_dir / f).exists()]
if missing:
    sys.exit(f"missing expected artifacts: {missing}")
print(f"all {len(expected)} expected artifacts present")
' "$OUT_DIR"

echo "Checking for host-only absolute paths ..."
if grep -rlI "$HOME" "$OUT_DIR" 2>/dev/null; then
    echo "error: build output references the build host's home directory" >&2
    exit 1
fi
if grep -rlI "/home/runner" "$OUT_DIR" 2>/dev/null; then
    echo "error: build output references the GitHub runner's path" >&2
    exit 1
fi

echo "OK"
