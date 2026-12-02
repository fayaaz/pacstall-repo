#!/usr/bin/env bash
# Static checks for this pacstall repository: layout, recipe syntax, metadata
# and generated SRCINFO. Does not download release artifacts; run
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

has_word() {
    case " $1 " in
        *" $2 "*) return 0 ;;
        *) return 1 ;;
    esac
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
        set -e
        source "$1"
        printf "pkgname=%s\n" "${pkgname:-}"
        printf "pkgver=%s\n" "${pkgver:-}"
        printf "arch=%s\n" "${arch[*]:-}"
        printf "provides=%s\n" "${provides[*]:-}"
        printf "replaces=%s\n" "${replaces[*]:-}"
        printf "breaks=%s\n" "${breaks[*]:-}"
        printf "depends=%s\n" "${depends[*]:-}"
        printf "makedepends=%s\n" "${makedepends[*]:-}"
        printf "source=%s\n" "${source[*]:-}"
        printf "source_amd64=%s\n" "${source_amd64[*]:-}"
        printf "source_arm64=%s\n" "${source_arm64[*]:-}"
        printf "sha256sums=%s\n" "${sha256sums[*]:-}"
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
    provides=$(value provides)
    replaces=$(value replaces)
    breaks=$(value breaks)
    depends=$(value depends)
    makedepends=$(value makedepends)
    source=$(value source)
    source_amd64=$(value source_amd64)
    source_arm64=$(value source_arm64)
    sums=$(value sha256sums)
    sums_amd64=$(value sha256sums_amd64)
    sums_arm64=$(value sha256sums_arm64)

    [ "$pkgname" = "$name" ] || fail "$recipe: pkgname '$pkgname' != '$name'"
    is_version "$pkgver" || fail "$recipe: pkgver '$pkgver' is not X.Y.Z"

    for target in amd64 arm64; do
        has_word "$arch" "$target" || fail "$recipe: arch is missing '$target'"
    done

    if [ -z "$source" ] && [ -z "$source_amd64" ] && [ -z "$source_arm64" ]; then
        fail "$recipe: no source, source_amd64 or source_arm64"
    fi
    if [ -n "$source_amd64" ] && ! is_single_sha256 "$sums_amd64"; then
        fail "$recipe: sha256sums_amd64 must be one SHA-256 digest; got '$sums_amd64'"
    fi
    if [ -n "$source_arm64" ] && ! is_single_sha256 "$sums_arm64"; then
        fail "$recipe: sha256sums_arm64 must be one SHA-256 digest; got '$sums_arm64'"
    fi
    if [ -n "$source" ] && [ -n "$sums" ] && ! is_single_sha256 "$sums"; then
        fail "$recipe: sha256sums must be one SHA-256 digest; got '$sums'"
    fi

    case "$name" in
        vmodv)
            case "$source_amd64" in
                *"/v${pkgver}/VmodV-${pkgver}-amd64-ubuntu24.04.deb") ;;
                *) fail "$recipe: source_amd64 must be the v$pkgver amd64 .deb; got '$source_amd64'" ;;
            esac
            case "$source_arm64" in
                *"/v${pkgver}/VmodV-${pkgver}-aarch64.AppImage") ;;
                *) fail "$recipe: source_arm64 must be the v$pkgver aarch64 AppImage; got '$source_arm64'" ;;
            esac
            ;;
        vmodv-git)
            case "$source" in
                *"git+https://github.com/fayaaz/VmodV.git"*"branch=main"*) ;;
                *) fail "$recipe: source must track the VmodV main branch; got '$source'" ;;
            esac
            # The base version tracks the pinned release so `-Si` and the
            # .SRCINFO metadata agree; pacstall still appends the commit hash.
            release_pkgver=$(sed -n 's/^pkgver="\(.*\)"/\1/p' "$ROOT/packages/vmodv/vmodv.pacscript")
            [ "$pkgver" = "$release_pkgver" ] \
                || fail "$recipe: pkgver '$pkgver' must match the vmodv recipe '$release_pkgver'"
            for relation in provides replaces breaks; do
                case "$relation" in
                    provides) relation_value=$provides ;;
                    replaces) relation_value=$replaces ;;
                    breaks) relation_value=$breaks ;;
                esac
                has_word "$relation_value" "vmodv" \
                    || fail "$recipe: $relation must include vmodv; got '$relation_value'"
            done
            has_word "$makedepends" "curl" \
                || fail "$recipe: makedepends must include curl (rustup-init)"
            has_word "$makedepends" "libgstreamer1.0-dev" \
                || fail "$recipe: makedepends must include libgstreamer1.0-dev"
            has_word "$depends" "libvulkan1" \
                || fail "$recipe: depends must include libvulkan1"
            ;;
        *)
            fail "$recipe: no package-specific validation for '$name'"
            ;;
    esac
done < "$ROOT/packagelist"

[ "$seen" -gt 0 ] || fail "packagelist has no packages"

# .SRCINFO and srclist are what pacstall's upgrade path and -Si read; keep them
# generated from the recipes.
bash "$ROOT/tools/gen-srcinfo.sh" --check || fail "SRCINFO files are stale"

[ "$status" -eq 0 ] || exit "$status"
echo "pacstall repository is valid ($seen package(s))"
