#!/usr/bin/env python3
"""Internal helper: map a platform name to its buildroot/board/<...> path.

Usage: _board_path.py <platform-name>  -> prints e.g. "riscv/rv32/sarvanetra-virt"
"""
import sys

# Static mapping kept explicit (rather than "clever" directory scanning)
# because it should be obvious to someone reading the repo for the first
# time. Add an entry whenever a new platform is wired up.
BOARD_PATHS = {
    "riscv32-sarvanetra-virt": "riscv/rv32/sarvanetra-virt",
    # Same Buildroot board/defconfig as riscv32-sarvanetra-virt -- the PLIC
    # variant differs only in its DTS and firmware wiring (both are config
    # YAML, not Buildroot board files), per configs/platforms/
    # riscv32-sarvanetra-virt-plic.yml's own header comment.
    "riscv32-sarvanetra-virt-plic": "riscv/rv32/sarvanetra-virt",
}


def main():
    platform = sys.argv[1]
    if platform not in BOARD_PATHS:
        sys.exit(
            f"no buildroot/board/... mapping for '{platform}' -- "
            f"add one to scripts/_board_path.py"
        )
    print(BOARD_PATHS[platform])


if __name__ == "__main__":
    main()
