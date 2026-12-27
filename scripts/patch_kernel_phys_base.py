#!/usr/bin/env python3
"""Shift vmlinux's PT_LOAD segments from Linux's own link-time assumption
(physical RAM starts at 0) to where this board's RAM actually is.

Why this is needed: 32-bit riscv MMU kernels are NOT relocatable --
CONFIG_RELOCATABLE requires 64BIT (confirmed directly from arch/riscv/Kconfig:
"depends on MMU && 64BIT && !XIP_KERNEL"). For a 32-bit build, PAGE_OFFSET is
a fixed 0xC0000000, and the kernel's own linker script sets each PT_LOAD
segment's p_paddr = p_vaddr - PAGE_OFFSET unconditionally -- i.e. it always
assumes physical RAM starts at 0x0, regardless of where the board's RAM
actually is. There is no Linux-side build config (no equivalent of OpenSBI's
FW_TEXT_START) to change this assumption; real bootloaders instead load the
flat `Image` binary (not vmlinux) at a chosen physical address and let the
kernel's own head.S self-relocate at runtime by comparing its actual PC to
its link-time addresses.

SarvaNetra's ELF loader (framework/loader/src/elf_parser.cpp, elf_loader.cpp)
doesn't do that: it loads vmlinux directly via its program headers and
trusts p_paddr literally as the guest-physical placement address, with no
PT_DYNAMIC/relocation support at all (by design -- see elf_parser.cpp's
check_target, ET_EXEC only). So for sim_runner to place the kernel inside
this board's actual RAM, p_paddr needs to be translated by +ram_base here,
once, after the kernel build and before firmware build (build_opensbi.sh
needs the *physical* kernel entry point for FW_JUMP_ADDR, computed the same
way -- see that script).

This reproduces exactly what a real bootloader + kernel self-relocation
would produce (RAM_BASE + the kernel's internal relative layout), just
computed here instead of by the kernel's own runtime code, since our loader
bypasses that runtime step by reading segment placement directly from the
ELF.

Usage: patch_kernel_phys_base.py <vmlinux-path> <ram-base>
Prints the kernel's translated physical entry point (decimal) to stdout --
nothing else -- for build_opensbi.sh to use as FW_JUMP_ADDR.
"""
import struct
import sys


def fail(msg):
    sys.exit(f"patch_kernel_phys_base.py: {msg}")


def main():
    if len(sys.argv) != 3:
        fail("usage: patch_kernel_phys_base.py <vmlinux-path> <ram-base>")
    path = sys.argv[1]
    ram_base = int(sys.argv[2], 0)

    with open(path, "r+b") as f:
        data = bytearray(f.read())

        if data[:4] != b"\x7fELF":
            fail(f"{path}: not an ELF file")
        ei_class = data[4]
        if ei_class != 1:
            fail(f"{path}: expected 32-bit ELF (EI_CLASS=1), got {ei_class}")
        if data[5] != 1:
            fail(f"{path}: expected little-endian ELF, got EI_DATA={data[5]}")

        e_entry, e_phoff = struct.unpack_from("<II", data, 24)
        e_phentsize, e_phnum = struct.unpack_from("<HH", data, 42)

        PT_LOAD = 1
        segments = []  # (header_offset, p_vaddr, p_paddr, p_memsz)
        for i in range(e_phnum):
            off = e_phoff + i * e_phentsize
            p_type, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align = (
                struct.unpack_from("<IIIIIIII", data, off)
            )
            if p_type == PT_LOAD:
                segments.append((off, p_vaddr, p_paddr, p_memsz))

        if not segments:
            fail(f"{path}: no PT_LOAD segments found")

        # Every PT_LOAD segment should share the same (vaddr - paddr) --
        # that's PAGE_OFFSET, confirmed constant across segments by Linux's
        # own vmlinux.lds.S (LOAD_OFFSET = PAGE_OFFSET for every section).
        # If this ever isn't true, our single-constant translation below
        # would silently misplace segments relative to each other, so abort
        # loudly instead of guessing.
        offsets = {vaddr - paddr for _, vaddr, paddr, _ in segments}
        if len(offsets) != 1:
            fail(
                "segments disagree on vaddr-paddr offset "
                f"({sorted(hex(o) for o in offsets)}) -- refusing to guess "
                "a single translation; this script's assumption no longer "
                "holds for this kernel build"
            )
        page_offset = offsets.pop()

        # Defensive: if the first segment's paddr is already >= ram_base,
        # this vmlinux was very likely already patched (e.g. a stale
        # rebuild) -- translating again would double-shift it.
        if segments[0][2] >= ram_base:
            fail(
                f"first segment's p_paddr (0x{segments[0][2]:x}) is already "
                f">= ram_base (0x{ram_base:x}) -- looks already patched; "
                "refusing to patch twice"
            )

        for off, vaddr, paddr, memsz in segments:
            new_paddr = paddr + ram_base
            # Elf32_Phdr: p_type@0, p_offset@4, p_vaddr@8, p_paddr@12 -- an
            # earlier version of this line used +8 (p_vaddr's offset) here
            # by mistake, which corrupted p_vaddr and left the real p_paddr
            # field untouched (confirmed via readelf -l: VirtAddr changed,
            # PhysAddr didn't -- sim_runner failed with the exact same
            # error as the unpatched file, since it only reads p_paddr).
            struct.pack_into("<I", data, off + 12, new_paddr)
            print(
                f"  segment vaddr=0x{vaddr:x}: paddr 0x{paddr:x} -> 0x{new_paddr:x}",
                file=sys.stderr,
            )

        f.seek(0)
        f.write(data)

    phys_entry = e_entry - page_offset + ram_base
    print(
        f"vmlinux entry (virtual 0x{e_entry:x}) -> physical 0x{phys_entry:x} "
        f"(PAGE_OFFSET=0x{page_offset:x}, ram_base=0x{ram_base:x})",
        file=sys.stderr,
    )
    print(phys_entry)


if __name__ == "__main__":
    main()
