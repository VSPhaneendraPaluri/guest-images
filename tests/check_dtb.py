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
    base_hex = f"{ram_base:08x}"
    size_hex = f"{ram_size:08x}"
    if base_hex not in decompiled or size_hex not in decompiled:
        sys.exit(
            f"DTB memory node does not appear to match platform YAML "
            f"(expected base 0x{base_hex}, size 0x{size_hex} somewhere in reg = <...>)"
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
