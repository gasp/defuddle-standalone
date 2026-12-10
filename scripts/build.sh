#!/usr/bin/env sh
# Usage: scripts/build.sh [VERSION]   (default: version pinned in package.json)
# Cross-compiles standalone defuddle binaries for every target into dist/.
set -eu
cd "$(dirname "$0")/.."

VERSION="${1:-}"
if [ -n "$VERSION" ]; then
  bun add --exact "defuddle@$VERSION" >/dev/null
fi
bun install
VERSION="$(bun -e 'console.log(require("defuddle/package.json").version)')"
echo "Building defuddle $VERSION"

rm -rf dist && mkdir -p dist
for target in linux-x64 linux-arm64 linux-x64-musl linux-arm64-musl darwin-x64 darwin-arm64; do
  out="dist/defuddle-$target"
  bun build src/main.ts --compile --minify \
    --target="bun-$target" \
    --define "DEFUDDLE_VERSION=\"$VERSION\"" \
    --define "DEFUDDLE_ASSET=\"defuddle-$target\"" \
    --outfile "$out" >/dev/null
  echo "  ✓ $out"
done

(cd dist && sha256sum defuddle-* > SHA256SUMS)
echo "$VERSION" > dist/VERSION
