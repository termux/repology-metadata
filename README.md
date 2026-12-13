[![Repology metadata](https://github.com/termux/repology-metadata/workflows/Repology%20metadata/badge.svg)](https://repology.org/repository/termux)

A repository which provides up-to-date metadata for [Repology](https://repology.org/).

It is updated automatically once per 6 hours by Github Actions.

## Format

`packages.json` is a JSON array with one object per package and subpackage,
consumed by the
[`TermuxJsonParser`](https://github.com/repology/repology-updater/blob/master/repology/parsers/parsers/termux.py)
of [repology-updater](https://github.com/repology/repology-updater). There is
no separate schema document; that parser is the reference for what is read.
The Repology side of the configuration is in
[`repos.d/termux.yaml`](https://github.com/repology/repology-updater/blob/master/repos.d/termux.yaml).

| Field                    | Source in `build.sh`                    | Notes                         |
|--------------------------|-----------------------------------------|-------------------------------|
| `name`                   | package directory name                  | Overridden by `TERMUX_PKG_REPOLOGY_METADATA_NAME` when set |
| `version`                | `TERMUX_PKG_VERSION`                    | Overridden by `TERMUX_PKG_REPOLOGY_METADATA_VERSION` when set; anything up to `+really` is stripped |
| `description`            | `TERMUX_PKG_DESCRIPTION`                |                               |
| `homepage`               | `TERMUX_PKG_HOMEPAGE`                   |                               |
| `category`               | `TERMUX_PKG_REPOLOGY_METADATA_CATEGORY` | Optional, omitted when unset  |
| `depends`                | `TERMUX_PKG_DEPENDS`                    |                               |
| `srcurl`                 | `TERMUX_PKG_SRCURL`                     | Optional                      |
| `maintainer`             | `TERMUX_PKG_MAINTAINER`                 |                               |
| `package_*_url`, `package_patch_*urls` | derived from the git tree | Links shown on repology.org   |
| `auto_updated`           | `TERMUX_PKG_AUTO_UPDATE`                |                               |

### Subpackages

Every `<name>.subpackage.sh` file gets its own entry, listed after its parent.
Subpackages ending in `-static`, `-data`, `-doc` or `-docs` are skipped by
default. Set `TERMUX_SUBPKG_GENERATE_REPOLOGY_METADATA` to `true` or `false` in
a `.subpackage.sh` file to override this for a single subpackage.
`name` is taken from the file name, `description` from
`TERMUX_SUBPKG_DESCRIPTION` and `depends` from `TERMUX_SUBPKG_DEPENDS`, with the
parent added according to `TERMUX_SUBPKG_DEPEND_ON_PARENT`. The recipe links
point to the `.subpackage.sh` file and the other fields are inherited from the
parent. Subpackages of packages with
`TERMUX_PKG_GENERATE_REPOLOGY_METADATA=false` are omitted, as are the `-static`
subpackages which are only created at build time.
A subpackage is also omitted if its parent is already listed under the same name
through `TERMUX_PKG_REPOLOGY_METADATA_NAME`.

### Category

`category` is parsed into the package category on Repology. Repology rules can
match on it, which helps to tell apart different projects that share a name,
see the `category` keyword in the
[repology-rules documentation](https://github.com/repology/repology-rules/blob/master/README.md#category).
As noted there, categories are not available for all repositories and each
repository has its own set of categories.
