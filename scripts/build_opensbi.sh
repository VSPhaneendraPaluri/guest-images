#!/usr/bin/env bash
# Build OpenSBI as a standalone fw_jump.elf (NOT fw_payload -- the kernel,
# dtb and initrd are loaded as separate files by sim_runner's own [boot]
# loader, so nothing should be embedded into the firmware). Runs on the
# GitHub Actions runner.
#
# FW_JUMP_ADDR is read back from vmlinux's actual ELF entry point rather
# than assumed, since that's the address OpenSBI needs to jump to and it
# must match exactly or the kernel entry point mismatches silently.
#
# Usage: build_opensbi.sh <platform-name> <out-dir>
set -euo pipefail

PLATFORM="${1:?usage: build_opensbi.sh <platform-name> <out-dir>}"
OUT_DIR="${2:?usage: build_opensbi.sh <platform-name> <out-dir>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE="${GITHUB_WORKSPACE:-$ROOT_DIR}"

OPENSBI_VERSION="$(python3 - "$ROOT_DIR/configs/sources.yml" <<'EOF'
import sys, yaml
with open(sys.argv[1]) as f:
    print(yaml.safe_load(f)["opensbi"])
EOF
)"

OSBI_PLATFORM="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get firmware.platform)"
DTB_ADDR="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get firmware.dtb_addr)"
BR_SRC_DIR="$WORKSPACE/br-src"
VMLINUX="$BR_SRC_DIR/output/images/vmlinux"

if [ ! -f "$VMLINUX" ]; then
    echo "error: $VMLINUX not found -- run build_buildroot.sh first" >&2
    exit 1
fi

KERNEL_ENTRY="$(readelf -h "$VMLINUX" | awk '/Entry point address/ {print $NF}')"
if [ -z "$KERNEL_ENTRY" ]; then
    echo "error: could not read vmlinux's entry point with readelf" >&2
    exit 1
fi
echo "vmlinux entry point: $KERNEL_ENTRY (-> FW_JUMP_ADDR)"

if [ ! -d "$WORKSPACE/opensbi" ]; then
    echo "Cloning OpenSBI $OPENSBI_VERSION ..."
    git clone --depth 1 --branch "$OPENSBI_VERSION" \
        https://github.com/riscv-software-src/opensbi.git "$WORKSPACE/opensbi"
fi

# Buildroot's internal toolchain prefix for this architecture, e.g.
# riscv32-buildroot-linux-musl-.
CROSS_COMPILE_PREFIX="$(ls "$BR_SRC_DIR"/output/host/bin/ | grep -m1 -- '-linux-musl-gcc$' | sed 's/gcc$//')"
export CROSS_COMPILE="$BR_SRC_DIR/output/host/bin/${CROSS_COMPILE_PREFIX}"

make -C "$WORKSPACE/opensbi" \
    PLATFORM="$OSBI_PLATFORM" \
    FW_JUMP_ADDR="$KERNEL_ENTRY" \
    FW_JUMP_FDT_ADDR="$DTB_ADDR" \
    FW_PIC=0 \
    -j"$(nproc)"
# FW_PIC=0: OpenSBI's "generic" platform defaults to a position-independent
# (ET_DYN) fw_jump.elf, but SarvaNetra's ELF loader only accepts a flat
# ET_EXEC image -- it has no relocation/PT_DYNAMIC support, by design (a
# fixed-address boot firmware never needs it). FW_PIC=0 forces a static,
# non-relocatable ET_EXEC build instead.

mkdir -p "$OUT_DIR"
cp "$WORKSPACE/opensbi/build/platform/$OSBI_PLATFORM/firmware/fw_jump.elf" "$OUT_DIR/"
