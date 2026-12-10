# AGENTS.md

Guidance for agents (and humans) working on **defuddle-standalone**. This repo publishes
self-contained `defuddle` binaries ([kepano/defuddle](https://github.com/kepano/defuddle)) for
macOS and Linux, so people without node/npm/npx can use it.

## Ground rules

- **Never install anything on the host.** Run every build, test and lint step in Docker
  (`oven/bun:1`, `debian:stable-slim`, `alpine`, `koalaman/shellcheck-alpine`, `rhysd/actionlint`).
- Run containers that write into the repo with `--user "$(id -u):$(id -g)" -e HOME=/tmp`, or
  files come out owned by root.
- Keep it minimal: few files, POSIX `sh` for scripts (no bashisms), no extra runtime dependencies.
- Commit messages: no AI attribution lines (`Co-Authored-By: Claude…`).
- `prompts/`, `dist/`, `node_modules/` and `test-old/` are git-ignored.

## Layout

| Path | Role |
|---|---|
| `src/main.ts` | Entry point: upstream CLI plus daily self-update |
| `scripts/build.sh` | Cross-compiles all 6 targets into `dist/` and writes `SHA256SUMS` |
| `.github/workflows/release.yml` | Cron, build, native smoke tests, GitHub release |
| `install.sh` | POSIX installer, also uploaded as a release asset |
| `test/fixture.html`, `test/smoke.sh` | Smoke test run against every binary |
| `package.json`, `bun.lock` | Pins `defuddle` plus its optional deps (`linkedom`, `turndown`, `temml`) |

## How it works

### Build

`bun build --compile` bundles `src/main.ts` together with the Bun runtime into a single binary
(~100 MB each). It cross-compiles from one Linux box:

`linux-x64`, `linux-arm64`, `linux-x64-musl`, `linux-arm64-musl`, `darwin-x64`, `darwin-arm64`
→ assets are named `defuddle-<target>`.

`build.sh` embeds two constants with `--define`:
- `DEFUDDLE_VERSION`: the upstream version. `--version` prints it, and the updater compares against it.
- `DEFUDDLE_ASSET`: this binary's own asset name. The updater downloads exactly that file, so it
  never has to detect libc at runtime.

Both are undefined in dev runs (`bun src/main.ts`). Version then reads `dev`, and self-update is off.

### Release pipeline (`release.yml`)

Triggers: cron `17 */6 * * *`, `workflow_dispatch` (inputs `version`, `force`), and pushes to
`main` that touch `src/**`, `scripts/build.sh` or the workflow.

1. **check**: read the latest version from `registry.npmjs.org/defuddle/latest`, and see whether release `v<ver>` exists.
   - Cron: build only if the release is missing.
   - Push: always build and test, but publish only if the release is missing (this validates CI changes).
   - Dispatch with `force`: rebuild and replace the assets (`gh release upload --clobber`).
2. **build**: `setup-bun` → `scripts/build.sh <ver>` → upload `dist/` as an artifact.
3. **test**: a matrix of native runners (`ubuntu-24.04`, `ubuntu-24.04-arm`, `macos-15`,
   `macos-15-intel`, plus Alpine via `docker run` on both Linux arches). It runs `test/smoke.sh`.
   macOS jobs ad-hoc codesign (`codesign --sign -`) and re-upload the signed binary.
4. **release**: assemble the Linux binaries and the *signed* darwin binaries plus `install.sh`, regenerate
   `SHA256SUMS`, then `gh release create v<ver> --latest`.

Everything is a single workflow on purpose: releases created with `GITHUB_TOKEN` do not trigger
other workflows.

To rebuild by hand, go to **Actions → release → Run workflow** (optionally pass a version, or tick *force*).

### Auto-update (`src/main.ts`)

Once a day, `defuddle` checks for a new release in the background and replaces itself in place,
after verifying the SHA-256 checksum. It never slows down or breaks the command you ran.

- `defuddle self-update`: update now, in the foreground with output, exit code 1 on failure
- `DEFUDDLE_NO_UPDATE=1`: turn off automatic updates (they are also off when `CI` is set)
- State and logs live in `${XDG_CACHE_HOME:-~/.cache}/defuddle-standalone/`:
  `last-check` (epoch ms), `updated` (pending one-line notice), `update.log` (background errors)

Mechanics:
- On a normal run, if `last-check` is older than 24h, the binary writes the timestamp first (claiming
  the slot), then spawns `process.execPath __update` detached with stdio ignored.
- `__update` (hidden) and `self-update` both call `update()`:
  1. GET `releases/latest` from the GitHub API
  2. compare semver
  3. download `SHA256SUMS` and `DEFUDDLE_ASSET`, then verify the hash
  4. write `.defuddle.new-<pid>` next to the real path of the binary, chmod 755, `rename()` over it
     (atomic; running processes keep the old inode)
- Background failures only append to `update.log`; never throw into the user's command.
- The next run prints `defuddle updated X → Y` (dim, stderr, TTY only) and deletes the notice.

### Installer (`install.sh`)

```sh
curl -fsSL https://github.com/gasp/defuddle-standalone/releases/latest/download/install.sh | sh
```

Steps: detect OS/arch/musl (Rosetta → arm64) → resolve the version (follows the `releases/latest`
redirect) → download with a progress bar (TTY + curl: HEAD for `Content-Length`, background curl,
poll the file size every 0.1s; otherwise plain lines; wget fallback) → verify against `SHA256SUMS`
(`sha256sum` or `shasum`) → `mv` into place → PATH hint, musl hint, skill recommendation
(printed only, never run).

Options (environment variables):

| Variable | Default | |
|---|---|---|
| `DEFUDDLE_VERSION` | latest | pin a version, e.g. `0.19.13` |
| `DEFUDDLE_INSTALL_DIR` | `~/.local/bin` | install location |
| `NO_COLOR` | | plain output |
| `DEFUDDLE_REPO` | `gasp/defuddle-standalone` | fork/mirror |
| `DEFUDDLE_DOWNLOAD_BASE` | GitHub release URL | mirror/test server holding the assets + `SHA256SUMS` |

Alpine/musl: `apk add libstdc++ libgcc` (the Bun runtime needs them).

## Usage

```sh
defuddle parse https://example.com --md          # markdown
defuddle parse page.html --json                  # html + markdown + metadata
defuddle parse https://example.com -p title      # one property
defuddle --help
```

## Common tasks

**Local build (Docker only):**
```sh
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD":/w -w /w oven/bun:1 sh scripts/build.sh
```

**Smoke test a build:**
```sh
docker run --rm -e BIN=dist/defuddle-linux-x64 -e VERSION=0.19.13 -e DEFUDDLE_NO_UPDATE=1 \
  -v "$PWD":/w -w /w debian:stable-slim sh test/smoke.sh
docker run --rm -e BIN=dist/defuddle-linux-x64-musl -e VERSION=0.19.13 -e DEFUDDLE_NO_UPDATE=1 \
  -v "$PWD":/w -w /w alpine sh -c 'apk add -q libstdc++ libgcc && sh test/smoke.sh'
```
arm64 and darwin binaries can't run locally (no QEMU), so CI covers them.

**Test the installer** against a local mirror: serve `dist/` with `python -m http.server` in a
container on a user-defined Docker network, then run
`DEFUDDLE_VERSION=x.y.z DEFUDDLE_DOWNLOAD_BASE=http://<server>:8000 sh install.sh` in another
container. Use `docker run -t` to exercise the progress bar.

**Test auto-update** without GitHub:
1. Build an "old" binary with `--define 'DEFUDDLE_VERSION="0.0.1"' --define 'DEFUDDLE_ASSET="defuddle-linux-x64"'`
   into `test-old/`.
2. Serve `dist/` plus a `release.json` shaped like the GitHub API
   (`{"tag_name":"v…","assets":[{"name":…,"browser_download_url":…}]}`).
3. Run with `DEFUDDLE_UPDATE_URL=http://<server>:8000/release.json`.
4. Check the background update, the 24h throttle, `self-update`, `DEFUDDLE_NO_UPDATE`, and a broken endpoint.

Note: `build.sh` runs `rm -rf dist`, so restart any server bind-mounting `dist/` after a rebuild.

**Lint:**
```sh
docker run --rm -v "$PWD":/w -w /w koalaman/shellcheck-alpine shellcheck -s sh install.sh scripts/build.sh test/smoke.sh
docker run --rm -v "$PWD":/w -w /w rhysd/actionlint:latest -no-color
```
Known ShellCheck false positives: SC2034 (`TTY`, `HAVE_CURL`) and SC2016 (the literal `$PATH` in the hint).

**Bump the defuddle version:** there's nothing to do, the cron handles it. To force it:
`gh workflow run release -R gasp/defuddle-standalone -f version=X.Y.Z`.

**Watch CI:** `gh run list -R gasp/defuddle-standalone` / `gh run view <id> --log-failed`.

## Gotchas (learned the hard way)

- **Upstream import path:** `defuddle`'s `exports` map hides `dist/cli.js`, so `src/main.ts` imports
  `../node_modules/defuddle/dist/cli.js` by relative path and calls the exported `createProgram()`.
  Upstream's own `require.main === module` guard stays false once bundled, so nothing parses twice.
- **`--version`:** commander captures upstream's `package.json` version in a closure, and
  calling `.version()` again throws (duplicate flag). `main.ts` intercepts `-V`/`--version` before
  commander sees it.
- **Optional deps are required:** the CLI needs `linkedom` and `turndown` (both optional in upstream).
  Keep them in `package.json` or the binary breaks at runtime.
- **musl builds** link against `libstdc++` and `libgcc`; the Alpine smoke tests install them.
- **macOS:** cross-compiled darwin binaries are ad-hoc signed on the macOS runners. Release
  only the signed copies, and regenerate `SHA256SUMS` after signing.
- **Versioning limitation:** tags mirror upstream (`v0.19.13`). A wrapper-only change, rebuilt with
  `force`, replaces the assets, but installed binaries won't auto-update to it (same version number).
  If that matters, introduce a suffix scheme and update `newer()` in `src/main.ts`.
- **Overwriting a running binary:** `cp` onto a running executable fails with "Text file busy". Always
  write a temp file and `mv`/`rename` it into place, as the installer and updater both do.

## License

MIT. defuddle is © kepano, MIT licensed.
