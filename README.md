# pacstall-repo

Pacstall repository for Fayaaz's packages.

## Install

The repository's default branch is `master`, which is the branch pacstall
assumes for a bare GitHub URL. Add it once:

```bash
sudo pacstall -A https://github.com/fayaaz/pacstall-repo
sudo pacstall -I vmodv
```

Upgrade and remove:

```bash
sudo pacstall -Up
sudo pacstall -R vmodv
```

## Packages

| Package | Description |
| --- | --- |
| `vmodv` | VmodV audio visualiser (Ubuntu 24.04+ / Debian 13+, amd64 or arm64). |

On **amd64** the VmodV recipe installs the release
`VmodV-<version>-amd64-ubuntu24.04.deb`; pacstall downloads it and apt resolves
the upstream dependency list, desktop entry and icon. The VmodV release has no
arm64 `.deb`, so on **arm64** the recipe extracts the release AppImage under
`/opt/vmodv` and adds the `modv`/`vmodv` launchers, desktop entry and icon.

## Updating VmodV

The VmodV recipe pins one release and its artifact checksums. After a VmodV
release ships the amd64 `.deb` and the arm64 AppImage, regenerate the recipe and
commit it here — no VmodV commit is needed:

```bash
tools/bump-vmodv.sh            # latest VmodV release
tools/bump-vmodv.sh --check    # non-zero when the recipe is stale
```

Use `--version X.Y.Z` to pin a specific release, `--asset-dir DIR` to hash
already-downloaded assets, or `--stdout` to print the recipe without writing it.

## Layout

| Path | Purpose |
| --- | --- |
| `packagelist` | Package names pacstall can install from this repository. |
| `packages/<name>/<name>.pacscript` | Recipe for each package. |
| `tools/bump-vmodv.sh` | Regenerates the pinned VmodV recipe from a release. |
| `tests/validate.sh` | Static repository and recipe checks, run in CI. |

`tests/validate.sh` checks the layout, recipe syntax, package/version metadata
and that each architecture's source and SHA-256 pair is present and shaped
correctly. It does not download the release artifacts.
