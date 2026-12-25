#!/usr/bin/env python3
"""Resolve one platform's YAML (configs/platforms/<name>.yml) to JSON on
stdout, so shell scripts can pull fields out with `jq` instead of each
reimplementing a YAML parser.

Usage:
    python3 scripts/load_platform.py riscv64-sarvanetra-virt
    python3 scripts/load_platform.py riscv64-sarvanetra-virt --get memory.ram_base
"""
import argparse
import json
import pathlib
import sys

try:
    import yaml
except ImportError:
    sys.exit("PyYAML is required (apt: python3-yaml, pip: pyyaml)")

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
PLATFORMS_DIR = REPO_ROOT / "configs" / "platforms"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("platform")
    parser.add_argument("--get", help="dotted path, e.g. memory.ram_base")
    args = parser.parse_args()

    path = PLATFORMS_DIR / f"{args.platform}.yml"
    if not path.exists():
        sys.exit(f"no such platform config: {path}")

    with open(path) as f:
        data = yaml.safe_load(f) or {}

    if args.get:
        node = data
        for part in args.get.split("."):
            if not isinstance(node, dict) or part not in node:
                sys.exit(f"field not found: {args.get}")
            node = node[part]
        if isinstance(node, (dict, list)):
            print(json.dumps(node))
        else:
            print(node)
    else:
        print(json.dumps(data))


if __name__ == "__main__":
    main()
