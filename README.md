# sarvanetra-guest-images

Guest Linux image build pipeline for the [SarvaNetra](https://github.com/VSPhaneendraPaluri/sarvanetra)
simulator. Every build runs on GitHub Actions (`ubuntu-latest`) -- nothing
here is meant to be built on a developer machine. Kept as a separate repo
from SarvaNetra itself: a new kernel/firmware revision shouldn't require
rebuilding the simulator, and vice versa.

## What this builds, today

One platform: **`riscv32-sarvanetra-virt`** -- RV32IMA + Sv32, matching
SarvaNetra's `boards/timer_mmio.ini` (CLINT-only, no PLIC). See
`configs/platforms/riscv32-sarvanetra-virt.yml` for the full rationale and
`dts/riscv/rv32-sarvanetra.dts` for the device tree, which documents every
placeholder value still to confirm against the real simulator.

Each build produces four independent files (not one combined blob), because
that's what SarvaNetra's `sim_runner` actually loads via a board INI's
`[boot]` section:

| File | What | How it's loaded |
|---|---|---|
| `fw_jump.elf` | OpenSBI firmware | ELF, `sim_runner` places it per its own program headers |
| `vmlinux` | Linux kernel | ELF (sim_runner requires ELF for `kernel`, not the flat `Image`) |
| `rv32-sarvanetra.dtb` | Device tree | raw bytes at `dtb_addr` |
| `rootfs.cpio` | BusyBox rootfs | raw bytes at `initrd_addr` |

Plus a `manifest.json` with sha256 hashes, the pinned source versions, and
the load addresses, so a consumer never has to guess a filename or address.

## Repository layout

| Path | Purpose |
|---|---|
| `.github/workflows/` | `build.yml` (every push/PR, matrix over all platforms), `build-one.yml` (manual, one platform), `release.yml` (tagged releases) |
| `configs/sources.yml` | Pinned upstream versions (Buildroot, Linux, BusyBox, OpenSBI) |
| `configs/platforms/*.yml` | One file per platform: architecture, addresses, artifact list |
| `buildroot/` | Buildroot `BR2_EXTERNAL` tree: `external.desc`/`external.mk`/`Config.in` plus per-board `defconfig`/`linux.fragment`/`busybox.fragment` |
| `dts/` | Device tree sources |
| `scripts/` | Build orchestration (`build_platform.sh` calls the rest in order) |
| `tests/` | Post-build checks (`check_platform.py` runs all of them) |
| `boards/` | Reference `[boot]`-section templates for SarvaNetra's own board INIs (not consumed automatically -- see `boards/README.md`) |

## Adding a platform

1. Add `configs/platforms/<name>.yml`.
2. Add `buildroot/board/<arch>/<variant>/{defconfig,linux.fragment,busybox.fragment}`.
3. Add `dts/<arch>/<name>.dts`.
4. Add the platform to `scripts/_board_path.py`'s mapping.
5. It's picked up automatically by the matrix build (`scripts/list_platforms.py`
   scans `configs/platforms/*.yml`) unless marked `draft: true`.

## Consuming a release in SarvaNetra

Download a tagged release's artifacts, then add a `[boot]` section (see
`boards/riscv/riscv32-sarvanetra-virt.ini.example`) to a board INI in the
SarvaNetra repo pointing at wherever you put them, alongside that board's
`[cpu]`/`[device.*]`/`[connect.*]` sections. Verify against the release's
`manifest.json` before trusting an artifact.
