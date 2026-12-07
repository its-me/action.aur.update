# AUR package update

Custom Action for keeping an AUR package's `PKGBUILD` current.

## Purpose

Checks upstream for a new version and, if one is found, bumps the package and pushes the change:

- **VCS packages** (a `PKGBUILD` with a `pkgver()` function): runs `makepkg -o` to re-derive `pkgver` from the latest commit, the same way a user's build would.
- **Release packages** (a static `pkgver=`): finds the GitHub source URL, looks up the latest upstream release, and updates `pkgver` and checksums if it changed.

If `PKGBUILD` changed, it's committed and pushed with `git`. `.SRCINFO` is not touched: [`action.aur.publish`](https://github.com/its-me/action.aur.publish) regenerates it before pushing to the AUR. Sets an `updated` output (`true`/`false`) so callers can conditionally run CI and publish steps afterward.

## How it works

### VCS packages

Runs `makepkg -o --nocheck` as the unprivileged `builder` user. This fetches the sources and runs `pkgver()`, which rewrites `pkgver=` in `PKGBUILD` when upstream has new commits.

### Release packages

1. **Find the upstream repository** — reads the fully-expanded `source` entries from `makepkg --printsrcinfo` (so variables like `${_pkgname}`, multi-line arrays and arch-specific `source_x86_64=` are resolved) and picks the first `github.com/<owner>/<repo>` URL that contains the current `pkgver`. Both `/archive/…` and `/releases/download/<tag>/…` URLs are supported. If none is found, the run fails.
2. **Work out the tag prefix** — whatever precedes `pkgver` in the URL's tag (e.g. `v` for `archive/refs/tags/v${pkgver}.tar.gz`).
3. **Find the latest version** — uses `target-tag` when given; otherwise the latest GitHub release, falling back to the most recent git tag for upstreams that never publish releases.
4. **Derive the new `pkgver`** — the tag minus the prefix and any leftover leading non-digit characters, so a tag-style change upstream (`v3.2` → `v.3.3`) still yields `3.3`. A tag that doesn't yield a valid `pkgver` fails the run.
5. **Bump** — if the version changed, rewrites `pkgver=` and, if present, `_tag=` (set to the literal upstream tag), then refreshes checksums with `updpkgsums`.

If the upstream tag can't be rebuilt from `pkgver` alone, keep it in a `_tag=` line and use `${_tag}` in the source URL; the action updates it on every bump.

### Commit and push

The commit message is `commit-message`, or `update to <pkgver>-<pkgrel>` when that's empty. Before pushing, the action rebases onto the branch tip (`git pull --rebase`), since the checkout may be pinned to a SHA another workflow has moved past. `pkgrel` is not changed.

The action runs in a Docker container based on [`ghcr.io/its-me/archlinux:builder`](https://github.com/its-me/image.archlinux), so it needs a Linux runner (e.g. `ubuntu-latest`).

## Usage

```yaml
on:
  schedule:
    - cron: '30 0 * * *'
  workflow_dispatch:

jobs:
  update:
    runs-on: ubuntu-latest
    permissions:
      contents: write
    outputs:
      updated: ${{ steps.update.outputs.updated }}
    steps:
      - uses: actions/checkout@v7

      - id: update
        uses: its-me/action.aur.update@v0
        with:
          path: release

  publish:
    needs: update
    if: needs.update.outputs.updated == 'true'
    runs-on: ubuntu-latest
    permissions:
      contents: read
    steps:
      - uses: actions/checkout@v7
        with:
          # the update job pushed a new commit; check out the branch tip, not the triggering SHA
          ref: ${{ github.ref_name }}

      - uses: its-me/action.aur.publish@v0
        with:
          path: release
          ssh-key: ${{ secrets.AUR_SSH_KEY }}
```

## Inputs

| Input | Required | Default | Description |
|---|---|---|---|
| `path` | no | `.` | Directory containing the `PKGBUILD` to update, relative to the repository root. Only needs to be set when the `PKGBUILD` lives in a subdirectory, e.g. a repo hosting more than one package. |
| `github-token` | no | `${{ github.token }}` | Token used by `gh` to query upstream releases and tags. Pushing uses the credentials `actions/checkout` stored, so the job needs `contents: write`. |
| `commit-message` | no | `update to <pkgver>-<pkgrel>` | Commit message for the update commit. An empty string falls back to the default. |
| `target-tag` | no | `''` | Explicit upstream tag to update to, bypassing the latest-release/tag lookup. Useful when the caller has its own logic for picking the target (e.g. filtering releases by a criterion not expressible as "latest"). Ignored for VCS packages. |
| `git-user-name` | no | `github-actions[bot]` | Git author name for the update commit. |
| `git-user-email` | no | `github-actions[bot]@users.noreply.github.com` | Git author email for the update commit. |

## Outputs

| Output | Description |
|---|---|
| `updated` | `'true'` if a new version was found and committed, `'false'` otherwise. It's a string, so compare it with `== 'true'`. |

## Permissions

The job needs `contents: write` to push the update commit.

## License

[MIT](LICENSE)
