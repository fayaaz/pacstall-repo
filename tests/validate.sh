#!/usr/bin/env bash
# Static checks for this pacstall repository: layout, recipe syntax and the
# metadata pacstall needs. Does not download release artifacts; run
# `tools/bump-vmodv.sh --check` for a release-asset freshness check.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
status=0
seen=0

fail() {
    echo "error: $*" >&2
    status=1
}

is_sha256() {
    [[ "$1" =~ ^[0-9a-f]{64}$ ]]
}

is_version() {
    [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

is_single_sha256() {
    read -r -a parts <<< "$1"
    [ "${#parts[@]}" -eq 1 ] && is_sha256 "${parts[0]}"
}

while IFS= read -r raw; do
    name=${raw%%#*}
    name=${name//[[:space:]]/}
    [ -n "$name" ] || continue
    seen=$((seen + 1))

    recipe="$ROOT/packages/$name/$name.pacscript"
    if [ ! -f "$recipe" ]; then
        fail "packagelist entry '$name' has no $recipe"
        continue
    fi

    bash -n "$recipe" || fail "$recipe is not valid bash"

    # Source the recipe in a subshell and inspect the values pacstall sees.
    # Sourcing only defines variables and functions.
    if ! metadata=$(bash -c '
        set -eu
        source "$1"
        printf "pkgname=%s\n" "${pkgname:-}"
        printf "pkgver=%s\n" "${pkgver:-}"
        printf "arch=%s\n" "${arch[*]:-}"
        printf "source_amd64=%s\n" "${source_amd64[*]:-}"
        printf "source_arm64=%s\n" "${source_arm64[*]:-}"
        printf "sha256sums_amd64=%s\n" "${sha256sums_amd64[*]:-}"
        printf "sha256sums_arm64=%s\n" "${sha256sums_arm64[*]:-}"
    ' _ "$recipe" 2>&1); then
        fail "$recipe could not be sourced: $metadata"
        continue
    fi

    value() {
        printf '%s\n' "$metadata" | sed -n "s/^$1=//p" | head -n1
    }

    pkgname=$(value pkgname)
    pkgver=$(value pkgver)
    arch=$(value arch)

    [ "$pkgname" = "$name" ] || fail "$recipe: pkgname '$pkgname' != '$name'"
    is_version "$pkgver" || fail "$recipe: pkgver '$pkgver' is not X.Y.Z"

    for target in amd64 arm64; do
        case " $arch " in
            *" $target "*) ;;
            *) fail "$recipe: arch is missing '$target'" ;;
        esac
    done

    source_amd64=$(value source_amd64)
    source_arm64=$(value source_arm64)
    case "$source_amd64" in
        *"/v${pkgver}/VmodV-${pkgver}-amd64-ubuntu24.04.deb") ;;
        *) fail "$recipe: source_amd64 must be the v$pkgver amd64 .deb; got '$source_amd64'" ;;
    esac
    case "$source_arm64" in
        *"/v${pkgver}/VmodV-${pkgver}-aarch64.AppImage") ;;
        *) fail "$recipe: source_arm64 must be the v$pkgver aarch64 AppImage; got '$source_arm64'" ;;
    esac

    sums_amd64=$(value sha256sums_amd64)
    sums_arm64=$(value sha256sums_arm64)
    if ! is_single_sha256 "$sums_amd64"; then
        fail "$recipe: sha256sums_amd64 must be one SHA-256 digest; got '$sums_amd64'"
    fi
    if ! is_single_sha256 "$sums_arm64"; then
        fail "$recipe: sha256sums_arm64 must be one SHA-256 digest; got '$sums_arm64'"
    fi
done < "$ROOT/packagelist"

[ "$seen" -gt 0 ] || fail "packagelist has no packages"
[ "$status" -eq 0 ] || exit "$status"
echo "pacstall repository is valid ($seen package(s))"
