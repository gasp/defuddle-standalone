# defuddle-standalone

Standalone, self-contained binaries of [defuddle](https://github.com/kepano/defuddle) by
[@kepano](https://github.com/kepano). It extracts the main content of a web page as clean Markdown or HTML.
**No node, npm or npx needed.** Runs on macOS and Linux, x64 and arm64 (glibc and musl).

## Install

```sh
curl -fsSL https://github.com/gasp/defuddle-standalone/releases/latest/download/install.sh | sh
```

This installs `defuddle` into `~/.local/bin`. Options (environment variables):

| Variable | Default | |
|---|---|---|
| `DEFUDDLE_VERSION` | latest | pin a version, e.g. `0.19.13` |
| `DEFUDDLE_INSTALL_DIR` | `~/.local/bin` | install location |
| `NO_COLOR` | | plain output |

Alpine/musl: `apk add libstdc++ libgcc` (the Bun runtime needs them).

## Usage

```sh
defuddle parse https://example.com --md          # markdown
defuddle parse page.html --json                  # html + markdown + metadata
defuddle parse https://example.com -p title      # one property
defuddle --help
```

**AI agents:** the [defuddle skill](https://www.skills.sh/obsidianmd/obsidian-skills/defuddle) teaches agents to use this CLI:

```sh
npx skills add https://github.com/obsidianmd/obsidian-skills --skill defuddle
```

## Updates

Once a day, `defuddle` checks for a new release in the background and replaces itself in place,
after verifying the SHA-256 checksum. It never slows down or breaks the command you ran.

- `defuddle self-update`: update now
- `DEFUDDLE_NO_UPDATE=1`: turn off automatic updates (they are also off when `CI` is set)
- State and logs live in `~/.cache/defuddle-standalone/`

## How releases work

[`.github/workflows/release.yml`](.github/workflows/release.yml) runs every 6 hours. If npm has a
`defuddle` version this repo has not released yet, it:

1. cross-compiles all 6 targets with `bun build --compile` (`scripts/build.sh`)
2. smoke-tests each binary on native runners (Linux x64/arm64, Alpine x64/arm64, macOS arm64/x64), ad-hoc codesigning the macOS builds
3. publishes release `v<version>` with the binaries, `SHA256SUMS` and `install.sh`

To rebuild by hand, go to **Actions → release → Run workflow** (optionally pass a version, or tick *force*).

Local build (Docker only):

```sh
docker run --rm -v "$PWD":/w -w /w oven/bun:1 sh scripts/build.sh
```

## License

MIT. defuddle is © kepano, MIT licensed.
