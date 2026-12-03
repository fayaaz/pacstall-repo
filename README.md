# pacstall-repo

Pacstall repository for Fayaaz's packages.

## Install

The repository's default branch is `main`, which is the branch pacstall
assumes for a bare GitHub URL. Add it once:

```bash
sudo pacstall -A https://github.com/fayaaz/pacstall-repo
sudo pacstall -I vmodv
```

`vmodv` installs the release artifact. To build VmodV from the latest `main`
instead, install the source package:

```bash
sudo pacstall -I vmodv-git
```

`vmodv` and `vmodv-git` provide the same binaries and cannot be installed
together.

Upgrade and remove:

```bash
sudo pacstall -Up
sudo pacstall -R vmodv        # or vmodv-git
```

## Packages

| Package | Description |
| --- | --- |
| `vmodv` | VmodV audio visualiser from the release `.deb`/AppImage (Ubuntu 24.04+ / Debian 13+, amd64 or arm64). |
| `vmodv-git` | The same VmodV layout built from the latest `main` source and tuned for the installing machine's CPU. Heavy first build. |

On **amd64** `vmodv` installs the release
`VmodV-<version>-amd64-ubuntu24.04.deb`; pacstall downloads it and apt resolves
the upstream dependency list, desktop entry and icon. The VmodV release has no
arm64 `.deb`, so on **arm64** it extracts the release AppImage under `/opt/vmodv`
and adds the `modv`/`vmodv` launchers, desktop entry and icon.

`vmodv-git` compiles `crates/Cargo.toml` with `cargo build --release` and
installs the same `/usr/lib/vmodv` + `/usr/share/vmodv` layout. It pulls a
stable Rust toolchain with `rustup` and downloads the crate graph, so the first
build is substantially larger and slower than installing `vmodv`. Pacstall adds
the source commit to the version automatically, so each new `main` commit is an
upgrade.

`vmodv-git` is built for the machine that compiles it: `RUSTFLAGS` adds
`-C target-cpu=native`, so the binary uses the host's full instruction set and
tuning model. It will not run on a CPU without those features, so use `vmodv`
if you need a portable install, and do not copy a `pacstall -B` build to
another machine.

## Updating VmodV

The `vmodv` recipe pins one release and its artifact checksums. A scheduled
workflow (`.github/workflows/update-vmodv.yml`) checks the latest VmodV release
daily, regenerates the recipe, validates it and commits the bump here. It can
also be run manually from the Actions tab. No VmodV commit is needed.

The same bump updates the base `pkgver` of `vmodv-git`. Pacstall has no
tag-derived `pkgver` (unlike Arch's `pkgver()`): its version is the static
`pkgver` plus `~git<commit>` for `-git` packages. Keeping that base equal to the
latest release tag means `pacstall -Si` and the generated `.SRCINFO` report the
right upstream version; the package still builds `main` and still upgrades on
every new commit.

To bump by hand:

```bash
tools/bump-vmodv.sh            # latest VmodV release (both recipes)
tools/bump-vmodv.sh --check    # non-zero when either recipe is stale
tools/bump-vmodv.sh --print-version  # latest release version only
```

Use `--version X.Y.Z` to pin a specific release, `--asset-dir DIR` to hash
already-downloaded assets, or `--stdout` to print the pinned recipe without
writing it. The bump tool also regenerates the per-package `.SRCINFO` files and
the root `srclist`, which pacstall's upgrade path and `-Si` read.
`tests/validate.sh` fails if the two recipes' `pkgver` values drift apart.

## Layout

| Path | Purpose |
| --- | --- |
| `packagelist` | Package names pacstall can install from this repository. |
| `packages/<name>/<name>.pacscript` | Recipe for each package. |
| `packages/<name>/.SRCINFO` | Generated metadata used by `pacstall -Up`/`-Si`. |
| `srclist` | Generated repository-wide metadata for `pacstall -Si`. |
| `tools/bump-vmodv.sh` | Regenerates the pinned VmodV recipe from a release. |
| `tools/gen-srcinfo.sh` | Regenerates `.SRCINFO` files and `srclist` from recipes. |
| `tests/validate.sh` | Static repository and recipe checks, run in CI. |

`tests/validate.sh` checks the layout, recipe syntax, package/version metadata,
each architecture's source and SHA-256 pair, and that `.SRCINFO`/`srclist` are
up to date. It does not download the release artifacts; `tools/bump-vmodv.sh
--check` does that for the pinned release.
