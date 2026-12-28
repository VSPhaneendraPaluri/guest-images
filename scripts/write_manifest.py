#!/usr/bin/env python3
"""Generate out/<platform>/manifest.json: sha256 of every expected artifact
plus the pinned source revisions, memory layout, and the fixed load
addresses sim_runner's [boot] section needs (dtb_addr, initrd_addr). The
format follows expectations/images.txt.

Usage: write_manifest.py <platform-name> <out-dir>
"""
import hashlib
import json
import pathlib
import subprocess
import sys
from datetime import datetime, timezone

try:
    import yaml
except ImportError:
    sys.exit("PyYAML is required (apt: python3-yaml, pip: pyyaml)")

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent


def sha256_of(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def git_commit() -> str:
    try:
        return subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=REPO_ROOT, text=True
        ).strip()
    except Exception:
        return "unknown"


def as_hex(value) -> str:
    return hex(value) if isinstance(value, int) else value


def main():
    platform_name = sys.argv[1]
    out_dir = pathlib.Path(sys.argv[2])

    with open(REPO_ROOT / "configs" / "platforms" / f"{platform_name}.yml") as f:
        platform = yaml.safe_load(f)
    with open(REPO_ROOT / "configs" / "sources.yml") as f:
        sources = yaml.safe_load(f)

    dtb_name = pathlib.Path(platform["dts"]).with_suffix(".dtb").name
    load_addresses = {
        dtb_name: as_hex(platform["firmware"]["dtb_addr"]),
    }
    if "initrd_addr" in platform["firmware"]:
        load_addresses["rootfs.cpio"] = as_hex(platform["firmware"]["initrd_addr"])

    artifacts = []
    for name in platform["artifacts"]:
        path = out_dir / name
        if not path.exists():
            sys.exit(f"cannot write manifest: missing artifact {path}")
        entry = {"file": name, "sha256": sha256_of(path)}
        if name in load_addresses:
            entry["load_address"] = load_addresses[name]
        artifacts.append(entry)

    manifest = {
        "schema_version": 1,
        "platform": platform_name,
        "architecture": platform["architecture"],
        "created_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "git_commit": git_commit(),
        "sources": {
            "buildroot": sources["buildroot"],
            "linux": platform["linux"]["version"],
            "opensbi": sources["opensbi"],
        },
        "memory": {
            "ram_base": as_hex(platform["memory"]["ram_base"]),
            "ram_size": as_hex(platform["memory"]["ram_size"]),
            **(
                {"kernel_offset": as_hex(platform["memory"]["kernel_offset"])}
                if "kernel_offset" in platform["memory"]
                else {}
            ),
        },
        "artifacts": artifacts,
    }

    manifest_path = out_dir / "manifest.json"
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print(f"Wrote {manifest_path}")


if __name__ == "__main__":
    main()
