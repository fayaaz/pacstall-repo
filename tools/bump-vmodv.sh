#!/usr/bin/env bash
# Regenerate the pinned VmodV recipe from a VmodV release.
#
# The pinned recipe stores one release and its artifact checksums: pacstall
# needs a version and a SHA-256 per source entry, so it cannot derive them from
# the git tags at install time. Run this after a VmodV release ships its
# artifacts and commit the regenerated recipe here. No VmodV commit is needed.
#
# The source-built `vmodv-git` package tracks `main`. Pacstall appends the
# commit hash to its version automatically, but its base `pkgver` is static, so
# this tool also sets it to the same release. That keeps `pacstall -Si` and the
# `.SRCINFO` metadata reporting the right upstream version.
#
# Usage:
#   tools/bump-vmodv.sh                     # latest published release
#   tools/bump-vmodv.sh --version 2.51.0    # explicit release
#   tools/bump-vmodv.sh --check             # exit 1 if either recipe is stale
#   tools/bump-vmodv.sh --stdout            # print instead of writing
#   tools/bump-vmodv.sh --print-version     # print the latest release version
#   tools/bump-vmodv.sh --asset-dir DIR     # use already-downloaded assets
#
# `--asset-dir` expects the two asset names exactly as attached to the release:
#   VmodV-<version>-amd64-ubuntu24.04.deb
#   VmodV-<version>-aarch64.AppImage
# Without it the assets are downloaded to a temporary directory. amd64 installs
# the .deb (pacstall hands it to apt); arm64 installs the AppImage because the
# release has no arm64 .deb.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TARGET="$ROOT/packages/vmodv/vmodv.pacscript"
GIT_TARGET="$ROOT/packages/vmodv-git/vmodv-git.pacscript"
SLUG="fayaaz/VmodV"

# GitHub rate-limits the unauthenticated API from shared CI runners. Use a
# token when one is available (the workflow passes GITHUB_TOKEN; `gh` sets
# GH_TOKEN for local runs).
github_api() {
    local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
    if [ -n "$token" ]; then
        curl -fsSL \
            -H "Authorization: Bearer ${token}" \
            -H "Accept: application/vnd.github+json" \
            "$@"
    else
        curl -fsSL -H "Accept: application/vnd.github+json" "$@"
    fi
}

# The base version of the source-built package. Its `source` stays on `main`;
# pacstall appends the commit hash, so only the base label needs bumping.
git_recipe_version() {
    [ -f "$GIT_TARGET" ] || return 0
    sed -n 's/^pkgver="\(.*\)"/\1/p' "$GIT_TARGET"
}

update_git_recipe() {
    [ -f "$GIT_TARGET" ] || return 0
    local tmp
    tmp=$(mktemp)
    # A new upstream version resets the recipe revision (pacscript 101: drop
    # pkgrel when pkgver changes); the next local build change bumps it again.
    sed -e "s/^pkgver=\"[^\"]*\"/pkgver=\"${VERSION}\"/" \
        -e '/^pkgrel=/d' "$GIT_TARGET" > "$tmp"
    install -m 0644 "$tmp" "$GIT_TARGET"
    rm -f "$tmp"
}

VERSION=""
ASSET_DIR=""
STDOUT=0
CHECK=0
PRINT_VERSION=0

usage() {
    cat <<'EOF'
Usage: tools/bump-vmodv.sh [options]
  --version VER      release version to pin (default: latest GitHub release)
  --asset-dir DIR    read the release assets from DIR instead of downloading
  --check            compare the generated recipes with the committed ones
  --stdout           print the generated recipe instead of writing it
  --print-version    print the resolved release version and exit
  -h, --help         show this help
EOF
}

die() {
    echo "error: $*" >&2
    exit 1
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)   VERSION="${2:?--version needs a value}"; shift 2 ;;
        --asset-dir) ASSET_DIR="${2:?--asset-dir needs a value}"; shift 2 ;;
        --check)     CHECK=1; shift ;;
        --stdout)    STDOUT=1; shift ;;
        --print-version) PRINT_VERSION=1; shift ;;
        -h|--help)   usage; exit 0 ;;
        *)           usage >&2; die "unknown argument: $1" ;;
    esac
done

if [ -z "$VERSION" ]; then
    command -v curl >/dev/null || die "curl is required to resolve the latest release"
    VERSION=$(github_api "https://api.github.com/repos/${SLUG}/releases/latest" \
        | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\{0,1\}\([0-9][0-9.]*\)".*/\1/p' \
        | head -n1)
    [ -n "$VERSION" ] || die "could not resolve the latest release from GitHub"
fi

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || die "version must be X.Y.Z (got '$VERSION')"

if [ "$PRINT_VERSION" -eq 1 ]; then
    printf '%s\n' "$VERSION"
    exit 0
fi

ASSET_AMD64="VmodV-${VERSION}-amd64-ubuntu24.04.deb"
ASSET_ARM64="VmodV-${VERSION}-aarch64.AppImage"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

if [ -n "$ASSET_DIR" ]; then
    [ -d "$ASSET_DIR" ] || die "asset directory does not exist: $ASSET_DIR"
    SRC_DIR=$(cd "$ASSET_DIR" && pwd)
else
    command -v curl >/dev/null || die "curl is required to download release assets"
    SRC_DIR="$WORKDIR"
    for asset in "$ASSET_AMD64" "$ASSET_ARM64"; do
        echo "downloading $asset" >&2
        curl -fL --retry 3 -o "$WORKDIR/$asset" \
            "https://github.com/${SLUG}/releases/download/v${VERSION}/${asset}" \
            || die "failed to download $asset"
    done
fi

for asset in "$ASSET_AMD64" "$ASSET_ARM64"; do
    [ -f "$SRC_DIR/$asset" ] || die "missing release asset: $SRC_DIR/$asset"
done

command -v sha256sum >/dev/null || die "sha256sum is required"

SUM_AMD64=$(sha256sum "$SRC_DIR/$ASSET_AMD64" | cut -d' ' -f1)
SUM_ARM64=$(sha256sum "$SRC_DIR/$ASSET_ARM64" | cut -d' ' -f1)

render() {
    sed -e "s|@PKGVER@|${VERSION}|g" \
        -e "s|@SUM_AMD64@|${SUM_AMD64}|g" \
        -e "s|@SUM_ARM64@|${SUM_ARM64}|g" <<'PACSCRIPT'
# Pacstall recipe for VmodV.
#
# amd64 installs the release .deb: pacstall downloads it and lets apt resolve
# the upstream dependency list, desktop entry and icon. The release has no
# arm64 .deb, so arm64 installs the fat AppImage under /opt/vmodv and adds the
# launchers, desktop entry and icon.
#
# Generated by tools/bump-vmodv.sh from the v@PKGVER@ release assets. Do not
# edit pkgver or the checksums by hand: run the tool after a release.
pkgname="vmodv"
pkgver="@PKGVER@"
pkgdesc="Modular audio visualiser with WebGPU/ISF scenes and live audio analysis"
url="https://github.com/fayaaz/VmodV"
license=("MIT")
maintainer=("Fayaaz <fayaaz.ahmed@gmail.com>")
arch=("amd64" "arm64")
# Only the arm64 path builds a package from scratch; the amd64 .deb carries its
# own dependency list. The AppImage bundles GStreamer and its plugin closure, so
# the host only needs Vulkan and the usual desktop libraries.
depends_arm64=("libvulkan1" "libxkbcommon-x11-0")
recommends_arm64=("mesa-vulkan-drivers")

source_amd64=("https://github.com/fayaaz/VmodV/releases/download/v${pkgver}/VmodV-${pkgver}-amd64-ubuntu24.04.deb")
sha256sums_amd64=("@SUM_AMD64@")
source_arm64=("https://github.com/fayaaz/VmodV/releases/download/v${pkgver}/VmodV-${pkgver}-aarch64.AppImage")
sha256sums_arm64=("@SUM_ARM64@")

package() {
    # amd64 never reaches this function: pacstall installs the .deb during
    # source fetching (deb_down) before package() runs.
    cd "${srcdir}"

    local appimage
    case "${CARCH}" in
        arm64) appimage="VmodV-${pkgver}-aarch64.AppImage" ;;
        *)
            fancy_message error "Unsupported architecture for the AppImage build: ${CARCH}"
            exit 1
            ;;
    esac

    # --appimage-extract extracts the SquashFS payload without FUSE; the
    # runtime binary is native to the host architecture pacstall builds on.
    chmod +x "${appimage}"
    rm -rf squashfs-root
    ./"${appimage}" --appimage-extract >/dev/null

    install -d "${pkgdir}/opt/vmodv"
    cp -a squashfs-root/. "${pkgdir}/opt/vmodv/"

    install -Dm644 squashfs-root/vmodv.desktop \
        "${pkgdir}/usr/share/applications/vmodv.desktop"
    install -Dm644 squashfs-root/vmodv.png \
        "${pkgdir}/usr/share/icons/hicolor/512x512/apps/vmodv.png"

    install -d "${pkgdir}/usr/bin"
    cat > "${pkgdir}/usr/bin/modv" <<'LAUNCHER'
#!/bin/sh
# AppRun resolves the bundled asset and GStreamer paths relative to its own
# location, so exec the installed AppDir directly.
exec /opt/vmodv/AppRun "$@"
LAUNCHER
    chmod 0755 "${pkgdir}/usr/bin/modv"
    ln -s modv "${pkgdir}/usr/bin/vmodv"
}
PACSCRIPT
}

render > "$WORKDIR/vmodv.pacscript"

if [ "$CHECK" -eq 1 ]; then
    [ -f "$TARGET" ] || die "no committed recipe to check at $TARGET"
    if ! diff -u "$TARGET" "$WORKDIR/vmodv.pacscript"; then
        die "vmodv recipe is stale for v$VERSION; run tools/bump-vmodv.sh --version $VERSION"
    fi
    actual_git=$(git_recipe_version)
    [ "$actual_git" = "$VERSION" ] \
        || die "vmodv-git recipe is stale for v$VERSION (has ${actual_git:-<none>}); run tools/bump-vmodv.sh --version $VERSION"
    bash "$ROOT/tools/gen-srcinfo.sh" --check \
        || die "srcinfo is stale for v$VERSION; run tools/gen-srcinfo.sh"
    echo "vmodv and vmodv-git recipes are up to date for v$VERSION" >&2
    exit 0
fi

if [ "$STDOUT" -eq 1 ]; then
    cat "$WORKDIR/vmodv.pacscript"
    exit 0
fi

mkdir -p "$(dirname "$TARGET")"
install -m 0644 "$WORKDIR/vmodv.pacscript" "$TARGET"
update_git_recipe
bash "$ROOT/tools/gen-srcinfo.sh"
echo "wrote $TARGET for v$VERSION"
if [ -f "$GIT_TARGET" ]; then
    echo "wrote $GIT_TARGET for v$VERSION"
fi
