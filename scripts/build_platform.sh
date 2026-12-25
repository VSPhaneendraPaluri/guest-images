#!/usr/bin/env bash
# Orchestrates one platform's full build: Buildroot -> DTB (+initrd patch)
# -> firmware -> collect -> verify -> manifest, into out/<platform>/. Runs
# on the GitHub Actions runner; invoked by .github/workflows/build.yml, or
# manually via workflow_dispatch -> .github/workflows/build-one.yml.
#
# Usage: build_platform.sh <platform-name>
set -euo pipefail

PLATFORM="${1:?usage: build_platform.sh <platform-name>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE="${GITHUB_WORKSPACE:-$ROOT_DIR}"
OUT_DIR="$WORKSPACE/out/$PLATFORM"

echo "=== Building $PLATFORM ==="
mkdir -p "$OUT_DIR"

FIRMWARE_KIND="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get firmware.kind)"

echo "--- 1/6: Buildroot (vmlinux + rootfs.cpio) ---"
bash "$ROOT_DIR/scripts/build_buildroot.sh" "$PLATFORM"

echo "--- 2/6: Compile device tree + patch initrd range ---"
bash "$ROOT_DIR/scripts/compile_dts.sh" "$PLATFORM" "$OUT_DIR"

echo "--- 3/6: Build firmware ($FIRMWARE_KIND) ---"
case "$FIRMWARE_KIND" in
    opensbi-jump)
        bash "$ROOT_DIR/scripts/build_opensbi.sh" "$PLATFORM" "$OUT_DIR"
        ;;
    *)
        echo "unknown firmware.kind: $FIRMWARE_KIND" >&2
        exit 1
        ;;
esac

echo "--- 4/6: Collect kernel + rootfs ---"
cp "$WORKSPACE/buildroot/output/images/vmlinux" "$OUT_DIR/"
cp "$WORKSPACE/buildroot/output/images/rootfs.cpio" "$OUT_DIR/"

echo "--- 5/6: Verify artifacts ---"
bash "$ROOT_DIR/scripts/verify_artifacts.sh" "$PLATFORM" "$OUT_DIR"

echo "--- 6/6: Generate manifest ---"
python3 "$ROOT_DIR/scripts/write_manifest.py" "$PLATFORM" "$OUT_DIR"

echo "=== Done: $OUT_DIR ==="
ls -lh "$OUT_DIR"
