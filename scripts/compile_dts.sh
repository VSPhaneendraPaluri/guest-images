#!/usr/bin/env bash
# Compile a platform's DTS to a DTB with dtc, then patch in /chosen
# linux,initrd-start / linux,initrd-end with fdtput once the real
# rootfs.cpio size is known (it can't be baked into the static .dts --
# see the comment at the top of dts/riscv/rv32-sarvanetra.dts).
#
# Must run AFTER build_buildroot.sh (needs buildroot/output/images/rootfs.cpio
# to exist) and BEFORE build_opensbi.sh (OpenSBI's FW_JUMP_FDT_ADDR needs the
# finished .dtb to exist at the address it'll be loaded at -- though it only
# needs the address, not the patched content, so order vs. patching is not
# strict, just keep it simple and do both here).
#
# Usage: compile_dts.sh <platform-name> <out-dir>
set -euo pipefail

PLATFORM="${1:?usage: compile_dts.sh <platform-name> <out-dir>}"
OUT_DIR="${2:?usage: compile_dts.sh <platform-name> <out-dir>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE="${GITHUB_WORKSPACE:-$ROOT_DIR}"

DTS_PATH="$ROOT_DIR/$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get dts)"
DTB_NAME="$(basename "${DTS_PATH%.dts}.dtb")"

mkdir -p "$OUT_DIR"
dtc -I dts -O dtb -o "$OUT_DIR/$DTB_NAME" "$DTS_PATH"
echo "Compiled $OUT_DIR/$DTB_NAME"

INITRD_ADDR="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get firmware.initrd_addr 2>/dev/null || true)"
ROOTFS_CPIO="$WORKSPACE/buildroot/output/images/rootfs.cpio"

if [ -n "$INITRD_ADDR" ] && [ -f "$ROOTFS_CPIO" ]; then
    SIZE=$(stat -c%s "$ROOTFS_CPIO" 2>/dev/null || stat -f%z "$ROOTFS_CPIO")
    INITRD_START=$(( INITRD_ADDR ))
    INITRD_END=$(( INITRD_START + SIZE ))
    echo "Patching initrd range into DTB: start=$(printf '0x%x' "$INITRD_START") end=$(printf '0x%x' "$INITRD_END") (rootfs.cpio is $SIZE bytes)"
    fdtput -t x "$OUT_DIR/$DTB_NAME" /chosen linux,initrd-start "$(printf '0x%x' "$INITRD_START")"
    fdtput -t x "$OUT_DIR/$DTB_NAME" /chosen linux,initrd-end "$(printf '0x%x' "$INITRD_END")"
elif [ -n "$INITRD_ADDR" ]; then
    echo "warning: platform declares firmware.initrd_addr but $ROOTFS_CPIO doesn't exist yet -- did build_buildroot.sh run first?" >&2
fi
