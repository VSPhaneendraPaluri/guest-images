#!/usr/bin/env bash
# Fetch the pinned Buildroot release and build the given platform's
# defconfig. Runs on the GitHub Actions runner ($GITHUB_WORKSPACE); not
# meant to be run on a developer machine.
#
# Usage: build_buildroot.sh <platform-name>
set -euo pipefail

PLATFORM="${1:?usage: build_buildroot.sh <platform-name>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE="${GITHUB_WORKSPACE:-$ROOT_DIR}"

BUILDROOT_VERSION="$(python3 - "$ROOT_DIR/configs/sources.yml" <<'EOF'
import sys, yaml
with open(sys.argv[1]) as f:
    print(yaml.safe_load(f)["buildroot"])
EOF
)"

BOARD_PATH="$(python3 "$ROOT_DIR/scripts/_board_path.py" "$PLATFORM")"
DEFCONFIG="$(python3 "$ROOT_DIR/scripts/load_platform.py" "$PLATFORM" --get buildroot.defconfig)"

if [ ! -d "$WORKSPACE/buildroot" ]; then
    echo "Fetching Buildroot $BUILDROOT_VERSION ..."
    curl -fsSL -o "$WORKSPACE/buildroot-${BUILDROOT_VERSION}.tar.xz" \
        "https://buildroot.org/downloads/buildroot-${BUILDROOT_VERSION}.tar.xz"
    tar -C "$WORKSPACE" -xf "$WORKSPACE/buildroot-${BUILDROOT_VERSION}.tar.xz"
    mv "$WORKSPACE/buildroot-${BUILDROOT_VERSION}" "$WORKSPACE/buildroot"
fi

echo "Configuring Buildroot for $PLATFORM ($DEFCONFIG) ..."
make -C "$WORKSPACE/buildroot" \
    BR2_EXTERNAL="$ROOT_DIR/buildroot" \
    BR2_DEFCONFIG="$ROOT_DIR/buildroot/board/${BOARD_PATH}/defconfig" \
    defconfig

echo "Building (this is the slow step) ..."
make -C "$WORKSPACE/buildroot" -j"$(nproc)"
