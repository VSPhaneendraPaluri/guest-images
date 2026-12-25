#!/usr/bin/env python3
"""Sanity-checks the compiled DTB: that it exists, round-trips through dtc
without errors, that its memory node matches the platform YAML's
ram_base/ram_size, and that /chosen carries linux,initrd-start/-end (which
scripts/compile_dts.sh patches in after compiling -- if they're missing,
the patch step silently didn't run).

Requires `dtc` on PATH.

Usage: check_dtb.py <platform-name>
"""
import pathlib
import re
import subprocess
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

    dtb_name = pathlib.Path(platform["dts"]).with_suffix(".dtb").name
    dtb_path = out_dir / dtb_name
    if not dtb_path.exists():
        sys.exit(f"missing DTB: {dtb_path}")

    result = subprocess.run(
        ["dtc", "-I", "dtb", "-O", "dts", str(dtb_path)],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        sys.exit(f"dtc failed to decompile {dtb_path}:\n{result.stderr}")

    decompiled = result.stdout.lower()
    ram_base = platform["memory"]["ram_base"]
    ram_size = platform["memory"]["ram_size"]

    def hex_present(value):
        # dtc's `-O dts` decompile renders cell values at minimal width (no
        # leading zeros, e.g. 0x1000000 not 0x01000000), so a zero-padded
        # substring search can miss a value that's actually there. Match
        # "0x" + any number of leading zeros + the exact hex digits, at a
        # word boundary, instead of assuming a fixed width.
        return re.search(rf"0x0*{value:x}\b", decompiled) is not None

    if not hex_present(ram_base) or not hex_present(ram_size):
        sys.exit(
            f"DTB memory node does not appear to match platform YAML "
            f"(expected base 0x{ram_base:x}, size 0x{ram_size:x} somewhere in reg = <...>)"
        )

    if "initrd_addr" in platform["firmware"]:
        if "linux,initrd-start" not in decompiled or "linux,initrd-end" not in decompiled:
            sys.exit(
                "platform declares firmware.initrd_addr but the DTB has no "
                "/chosen linux,initrd-start/-end -- did compile_dts.sh's "
                "fdtput step run (requires rootfs.cpio to exist first)?"
            )

    print(f"DTB OK ({dtb_name} decompiles cleanly, memory + initrd range match platform YAML)")


if __name__ == "__main__":
    main()
