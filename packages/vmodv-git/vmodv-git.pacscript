# Pacstall recipe for VmodV built from source.
#
# Installs the same layout as the release `vmodv` package: the binary under
# /usr/lib/vmodv, the `modv`/`vmodv` launchers, the ISF corpus, Point10
# textures, MilkDrop presets, desktop entry and icon. The build pulls a stable
# Rust toolchain with rustup and compiles the workspace with cargo, so the
# first build downloads a toolchain plus crates and takes a while.
#
# Because the package is compiled on the machine that installs it, the build is
# tuned for that CPU: `-C target-cpu=native` lets rustc use the host's full
# instruction set and tuning model (e.g. znver5 plus AVX-512 on a Zen 5). The
# resulting binary is not portable, which is fine for a normal `pacstall -I`
# but means a `pacstall -B` .deb should not be copied to a different machine.
#
# This package tracks the `main` branch. Pacstall adds the eight-character git
# commit to the version automatically, so a new commit is an upgrade even when
# pkgver is unchanged. The scheduled workflow keeps pkgver equal to the latest
# VmodV release tag so `-Si` and .SRCINFO report the right upstream version.
pkgname="vmodv-git"
pkgver="2.51.1"
# Recipe revision 2 adds native codegen; bump for later build changes.
pkgrel=2
pkgdesc="Modular audio visualiser with WebGPU/ISF scenes, built from the latest VmodV source"
url="https://github.com/fayaaz/VmodV"
license=("MIT")
maintainer=("Fayaaz <fayaaz.ahmed@gmail.com>")
arch=("amd64" "arm64")
provides=("vmodv")
replaces=("vmodv")
breaks=("vmodv")
recommends=("mesa-vulkan-drivers")

depends=(
    "libasound2"
    "libpipewire-0.3-0"
    "libgstreamer1.0-0"
    "libgstreamer-plugins-base1.0-0"
    "libglib2.0-0"
    "libvulkan1"
    "libxkbcommon-x11-0"
    "gstreamer1.0-plugins-base"
    "gstreamer1.0-plugins-good"
    "gstreamer1.0-libav"
    "gstreamer1.0-pipewire"
)

makedepends=(
    "curl"
    "ca-certificates"
    "build-essential"
    "pkg-config"
    "libvulkan-dev"
    "libasound2-dev"
    "libudev-dev"
    "libpipewire-0.3-dev"
    "libgstreamer1.0-dev"
    "libgstreamer-plugins-base1.0-dev"
    "libclang-dev"
    "libxkbcommon-dev"
    "libgl1-mesa-dev"
    "libwayland-dev"
    "libx11-dev"
)

source=("git+https://github.com/fayaaz/VmodV.git#branch=main")
external_connection=true

build() {
    cd "VmodV"

    # Use the official rustup installer rather than the distro `rustup`
    # package: the distro binary expects to live in CARGO_HOME, while the
    # installer puts its shims there. Keep both the toolchain and the crate
    # cache inside the build directory because the pacstall sandbox has a
    # read-only home. Exporting PATH here (rather than in prepare) matters
    # because each pacstall function runs separately.
    export RUSTUP_HOME="${srcdir}/.rustup"
    export CARGO_HOME="${srcdir}/.cargo"
    export PATH="${CARGO_HOME}/bin:${PATH}"

    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
        -o "${srcdir}/rustup-init.sh"
    sh "${srcdir}/rustup-init.sh" -y --profile minimal \
        --default-toolchain stable --no-modify-path

    # This package only ever runs on the machine that compiles it, so build for
    # that CPU instead of the generic x86-64/arm64 baseline. One codegen unit
    # lets rustc optimise across the whole crate; it costs build time, which is
    # acceptable for a package that is already a long source build.
    export RUSTFLAGS="-C target-cpu=native"
    export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1

    cargo build --locked --release -j"${NCPU}" \
        --manifest-path crates/Cargo.toml \
        -p modv-app --bin modv
}

package() {
    cd "VmodV"

    install -Dm755 crates/target/release/modv \
        "${pkgdir}/usr/lib/vmodv/modv"
    install -Dm755 packaging/vmodv/log-run.sh \
        "${pkgdir}/usr/lib/vmodv/log-run.sh"
    install -Dm755 packaging/vmodv/deb-launcher.sh \
        "${pkgdir}/usr/bin/modv"
    ln -s modv "${pkgdir}/usr/bin/vmodv"

    install -d "${pkgdir}/usr/share/vmodv"
    cp -a resources/isf "${pkgdir}/usr/share/vmodv/isf"
    cp -a resources/point10/textures "${pkgdir}/usr/share/vmodv/textures"
    cp -a resources/milkdrop "${pkgdir}/usr/share/vmodv/milkdrop"

    install -Dm644 packaging/vmodv/vmodv.desktop \
        "${pkgdir}/usr/share/applications/vmodv.desktop"
    install -Dm644 resources/icon.png \
        "${pkgdir}/usr/share/icons/hicolor/512x512/apps/vmodv.png"
    install -Dm644 LICENSE "${pkgdir}/usr/share/doc/vmodv/copyright"
    install -Dm644 THIRD_PARTY_NOTICES.md \
        "${pkgdir}/usr/share/doc/vmodv/THIRD_PARTY_NOTICES.md"

    find "${pkgdir}/usr/share/vmodv" -type d -exec chmod 0755 {} +
    find "${pkgdir}/usr/share/vmodv" -type f -exec chmod 0644 {} +
}
