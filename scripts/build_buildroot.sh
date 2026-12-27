#!/usr/bin/env bash
# Fetch the pinned Buildroot release and build the given platform's
# defconfig. Runs on the GitHub Actions runner ($GITHUB_WORKSPACE); not
# meant to be run on a developer machine.
#
# Downloaded/built Buildroot lives at $WORKSPACE/br-src, deliberately NOT at
# $WORKSPACE/buildroot -- that path is this repo's own Buildroot EXTERNAL
# tree (buildroot/external.desc, buildroot/board/...), checked into git.
# $GITHUB_WORKSPACE is the repo checkout root, so $WORKSPACE/buildroot IS
# that external tree; reusing the name here would make this script think a
# previous checkout already had upstream Buildroot extracted, skip the
# download, and then fail with "No rule to make target 'defconfig'" because
# it tried to build against the external tree instead of real Buildroot.
#
# Usage: build_buildroot.sh <platform-name>
set -euo pipefail

PLATFORM="${1:?usage: build_buildroot.sh <platform-name>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE="${GITHUB_WORKSPACE:-$ROOT_DIR}"
BR_SRC_DIR="$WORKSPACE/br-src"

BUILDROOT_VERSION="$(python3 - "$ROOT_DIR/configs/sources.yml" <<'EOF'
import sys, yaml
with open(sys.argv[1]) as f:
    print(yaml.safe_load(f)["buildroot"])
EOF
)"

BOARD_PATH="$(python3 "$ROOT_DIR/scripts/_board_path.py" "$PLATFORM")"

# Check for the Makefile itself, not just the directory: the "br-src/dl"
# cache step (actions/cache, restoring only that subpath) has to create the
# br-src/ parent to put dl/ inside it, so on a cache hit br-src/ exists with
# just dl/ in it -- Buildroot itself was never fetched or extracted. A bare
# directory-existence check was fooled by that into skipping this whole
# block, leaving make running with no Buildroot Makefile present at all
# ("No rule to make target 'defconfig'").
if [ ! -f "$BR_SRC_DIR/Makefile" ]; then
    echo "Fetching Buildroot $BUILDROOT_VERSION ..."
    curl -fsSL -o "$WORKSPACE/buildroot-${BUILDROOT_VERSION}.tar.xz" \
        "https://buildroot.org/downloads/buildroot-${BUILDROOT_VERSION}.tar.xz"
    tar -C "$WORKSPACE" -xf "$WORKSPACE/buildroot-${BUILDROOT_VERSION}.tar.xz"
    # br-src/ may already exist here (just a cache-restored dl/ inside it,
    # per the comment above) -- a plain mv onto an existing directory nests
    # the extracted tree inside it instead of replacing it. Merge in that
    # case so the restored dl/ (the thing actually worth caching) survives;
    # otherwise br-src/ doesn't exist yet and a plain mv is fine.
    if [ -d "$BR_SRC_DIR" ]; then
        cp -a "$WORKSPACE/buildroot-${BUILDROOT_VERSION}/." "$BR_SRC_DIR/"
        rm -rf "$WORKSPACE/buildroot-${BUILDROOT_VERSION}"
    else
        mv "$WORKSPACE/buildroot-${BUILDROOT_VERSION}" "$BR_SRC_DIR"
    fi
fi

echo "Configuring Buildroot for $PLATFORM ..."
make -C "$BR_SRC_DIR" \
    BR2_EXTERNAL="$ROOT_DIR/buildroot" \
    BR2_DEFCONFIG="$ROOT_DIR/buildroot/board/${BOARD_PATH}/defconfig" \
    defconfig

echo "Building (this is the slow step) ..."
make -C "$BR_SRC_DIR" -j"$(nproc)"
