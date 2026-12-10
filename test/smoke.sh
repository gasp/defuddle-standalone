#!/bin/sh
# Usage: BIN=dist/defuddle-xxx VERSION=x.y.z sh test/smoke.sh
set -eu
got="$("$BIN" --version)"
[ "$got" = "$VERSION" ] || { echo "version mismatch: got $got want $VERSION"; exit 1; }
"$BIN" parse test/fixture.html --md | grep -q "\*\*main\*\* content"
[ "$("$BIN" parse test/fixture.html -p title)" = "Hello Fixture" ]
echo "ok: $BIN $got"
