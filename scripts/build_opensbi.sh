#!/usr/bin/env bash
# Build OpenSBI as a standalone fw_jump.elf (NOT fw_payload -- the kernel,
# dtb and initrd are loaded as separate files by sim_runner's own [boot]
# loader, so nothing should be embedded into the firmware). Runs on the
# GitHub Actions runner.
#
# FW_JUMP_ADDR must be the kernel's real PHYSICAL entry address (OpenSBI
# jumps to it with the MMU still off) -- NOT vmlinux's raw ELF e_entry,
# which for a 32-bit riscv kernel is a *virtual* address under the fixed
# PAGE_OFFSET=0xC0000000 convention and isn't inside RAM at all. This script
# calls patch_kernel_phys_base.py, which (a) shifts every PT_LOAD segment's
# p_paddr in vmlinux from Linux's own link-time assumption (RAM starts at
# 0x0 -- there's no kernel-side equivalent of OpenSBI's FW_TEXT_START to
# change this) to this board's kernel base (see below), since SarvaNetra's
# loader trusts p_paddr literally with no relocation support, and (b)
# prints the correspondingly-translated physical entry point for use as
# FW_JUMP_ADDR below. See that script's own header comment for the full
# reasoning.
#
# The kernel is placed at memory.ram_base + memory.kernel_offset, NOT at
# plain ram_base -- ram_base is where THIS firmware itself is linked
# (FW_TEXT_START below) and loaded, and sim_runner's loader has no
# collision detection between the firmware and kernel ELFs it loads (both
# trust p_paddr literally). Placing the kernel at plain ram_base used to
# make the kernel's own load silently overwrite the firmware's bytes in
# RAM before the CPU executed a single firmware instruction -- confirmed
# by instrumenting the CPU plugin directly: zero mret/trap/page-walk
# activity occurred before the boot died, meaning the firmware never
# actually ran. kernel_offset gives the kernel its own, non-overlapping
# region of RAM. See the platform YAML's own comment block for the full
# writeup.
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
RAM_BASE="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get memory.ram_base)"
KERNEL_OFFSET="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get memory.kernel_offset)"
KERNEL_BASE="$(( RAM_BASE + KERNEL_OFFSET ))"
BR_SRC_DIR="$WORKSPACE/br-src"
VMLINUX="$BR_SRC_DIR/output/images/vmlinux"

if [ ! -f "$VMLINUX" ]; then
    echo "error: $VMLINUX not found -- run build_buildroot.sh first" >&2
    exit 1
fi

KERNEL_ENTRY="$(python3 "$ROOT_DIR/scripts/patch_kernel_phys_base.py" "$VMLINUX" "$KERNEL_BASE")"
if [ -z "$KERNEL_ENTRY" ]; then
    echo "error: patch_kernel_phys_base.py produced no entry point" >&2
    exit 1
fi
echo "kernel base: $(printf '0x%x' "$KERNEL_BASE") (ram_base + kernel_offset)"
echo "kernel physical entry point: $KERNEL_ENTRY (-> FW_JUMP_ADDR)"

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
    PLATFORM_RISCV_ISA="rv32ima_zicsr_zifencei" \
    PLATFORM_RISCV_ABI="ilp32" \
    FW_TEXT_START="$RAM_BASE" \
    FW_JUMP_ADDR="$KERNEL_ENTRY" \
    FW_JUMP_FDT_ADDR="$DTB_ADDR" \
    platform-cflags-y="-fno-pie -fno-PIE" \
    platform-ldflags-y="-Wl,-no-pie" \
    -j"$(nproc)"
# PLATFORM_RISCV_ISA/_ABI are forced explicitly (not left to OpenSBI's own
# auto-detection from the compiler's default -march): disabling RVC in
# Buildroot's own defconfig (BR2_RISCV_ISA_RVC not set) only affects the
# KERNEL build, not OpenSBI's separate build invocation here, and OpenSBI's
# Makefile guesses its own ISA string from the toolchain's default rather
# than inheriting that setting -- confirmed this is a known, commonly-hit
# pitfall (others report the exact same thing: RVC unchecked in Buildroot,
# yet OpenSBI's own boot banner still reports "Boot HART ISA rv32imafdcsu").
# Disassembling a first build's fw_jump.elf with compressed-instruction
# support confirmed it directly: its very first branch (a `c.jal` at
# entry+0xc) is a 16-bit compressed instruction, which SarvaNetra's rv32i
# core cannot decode at all (no 16-bit-aligned fetch path -- see
# models/riscv/cpu/rv32i/rv32i_decode.cpp) -- it faulted immediately, and
# since mtvec is still unset at that point (OpenSBI doesn't write it until
# later in its own init), the trap landed PC at 0 and looped there forever,
# matching sim_runner's "CPU halted at pc 0x0" with zero instructions
# retired. ima_zicsr_zifencei matches exactly what's actually implemented
# (RVM/RVA per the board's defconfig, no RVC, and modern toolchains require
# zicsr/zifencei spelled out explicitly for CSR/fence.i instructions, which
# OpenSBI's own startup code uses). ABI ilp32 (not ilp32d/f): this core
# implements no F/D extension.
# OpenSBI's own Makefile (confirmed by reading it directly -- an earlier
# FW_PIC=0 attempt here did nothing, because this version doesn't gate PIE on
# FW_PIC at all) unconditionally adds `-fPIE -pie` to CFLAGS and
# `-Wl,-pie` to ELFFLAGS for every build, producing an ET_DYN fw_jump.elf.
# SarvaNetra's ELF loader only accepts a flat ET_EXEC image (no
# relocation/PT_DYNAMIC support, by design -- a fixed-address boot firmware
# never needs it). The Makefile appends $(platform-cflags-y)/
# $(platform-ldflags-y) *after* those hardcoded PIE flags.
#
# A first attempt here used a bare "-no-pie" for platform-ldflags-y and
# produced a byte-identical ET_DYN binary -- no effect at all. Root cause:
# the hardcoded flag it has to beat, -Wl,-pie, is a direct linker
# passthrough (bypasses GCC's own -pie/-no-pie state tracking entirely), so
# GCC's driver-level -no-pie doesn't cancel it -- there's nothing telling ld
# itself to stop. -Wl,-no-pie is ld's own equivalent option (added to ld
# directly, specifically because the GCC-level flag alone caused this exact
# confusion for other projects); passing it the same way as the flag it's
# overriding, as the last -Wl,-pie/-no-pie on the command line, is what
# actually wins -- confirmed by this producing a genuinely different ET_EXEC
# binary (a different file size from the ET_DYN build) on the next attempt.
#
# That ET_EXEC binary still wasn't loadable, though: its segments came out
# at paddr 0x0 (confirmed via readelf -l), outside the board's RAM. OpenSBI's
# "generic" platform is deliberately relocatable by default -- it reads its
# own load address from the FDT at runtime via the PIE/-Wl,-pie mechanism
# we just disabled, rather than being linked at a fixed address. FW_TEXT_START
# is the explicit, documented alternative for exactly this case (a
# non-relocatable firmware build): "Firmware load address configuration.
# This is mandatory" when not using dynamic relocation. It has to match
# where the board actually maps RAM (memory.ram_base in the platform YAML),
# or the firmware links at whatever default (here, 0x0) and every segment
# ends up outside any declared memory component.

mkdir -p "$OUT_DIR"
cp "$WORKSPACE/opensbi/build/platform/$OSBI_PLATFORM/firmware/fw_jump.elf" "$OUT_DIR/"
