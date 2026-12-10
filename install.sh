#!/bin/sh
# defuddle standalone installer — no node/npm required.
#   curl -fsSL https://github.com/gasp/defuddle-standalone/releases/latest/download/install.sh | sh
# Env: DEFUDDLE_VERSION=0.19.13   DEFUDDLE_INSTALL_DIR=~/.local/bin   NO_COLOR=1
#      DEFUDDLE_DOWNLOAD_BASE=<mirror url containing the assets + SHA256SUMS>
set -eu

REPO="${DEFUDDLE_REPO:-gasp/defuddle-standalone}"
INSTALL_DIR="${DEFUDDLE_INSTALL_DIR:-$HOME/.local/bin}"

# ── style ────────────────────────────────────────────────────────────────
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  TTY=1; B=$(printf '\033[1m'); D=$(printf '\033[2m'); R=$(printf '\033[31m')
  G=$(printf '\033[32m'); C=$(printf '\033[36m'); N=$(printf '\033[0m')
else
  TTY=; B=; D=; R=; G=; C=; N=
fi
ok()   { printf '  %s✓%s %s\n' "$G" "$N" "$*"; }
die()  { [ -n "$TTY" ] && printf '\033[?25h\r\033[K'; printf '  %s✗ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
info() { printf '  %s%s%s\n' "$D" "$*" "$N"; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t defuddle)
cleanup() { [ -n "${PID:-}" ] && kill "$PID" 2>/dev/null; [ -n "$TTY" ] && printf '\033[?25h'; rm -rf "$TMP"; }
trap cleanup EXIT
trap 'exit 130' INT TERM

if command -v curl >/dev/null 2>&1; then HAVE_CURL=1
elif command -v wget >/dev/null 2>&1; then HAVE_CURL=
else die "curl or wget is required"; fi

fetch() { # url dest
  if [ -n "$HAVE_CURL" ]; then curl -fsSL --retry 2 -o "$2" "$1"; else wget -q -O "$2" "$1"; fi
}

printf '\n  %sdefuddle%s %sstandalone installer%s\n\n' "$B" "$N" "$D" "$N"

# ── detect ───────────────────────────────────────────────────────────────
case "$(uname -s)" in
  Linux) os=linux ;; Darwin) os=darwin ;;
  *) die "unsupported OS: $(uname -s) (macOS and Linux only)" ;;
esac
case "$(uname -m)" in
  x86_64|amd64) arch=x64 ;; aarch64|arm64) arch=arm64 ;;
  *) die "unsupported architecture: $(uname -m)" ;;
esac
# Rosetta: prefer the native arm64 build on Apple Silicon
if [ "$os" = darwin ] && [ "$arch" = x64 ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = 1 ]; then arch=arm64; fi
libc=
if [ "$os" = linux ]; then
  if ls /lib/ld-musl-* >/dev/null 2>&1 || (ldd --version 2>&1 | grep -qi musl); then libc=-musl; fi
fi
asset="defuddle-$os-$arch$libc"
ok "platform ${C}$os/$arch${libc:+ (musl)}${N}"

# ── resolve version ──────────────────────────────────────────────────────
version="${DEFUDDLE_VERSION:-}"
if [ -z "$version" ]; then
  if [ -n "$HAVE_CURL" ]; then
    url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest") || die "cannot reach GitHub"
  else
    url=$(wget -S --spider "https://github.com/$REPO/releases/latest" 2>&1 | sed -n 's/^ *Location: //p' | tail -1)
  fi
  version=${url##*/tag/v}
  case "$version" in ''|*/*) die "no release found for $REPO" ;; esac
fi
version=${version#v}
base="${DEFUDDLE_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/v$version}"

# ── download (with progress bar) ─────────────────────────────────────────
human() { # bytes -> "12.3"
  printf '%d.%d' $(( $1 / 1048576 )) $(( ($1 % 1048576) * 10 / 1048576 ))
}
bar() { # done total
  w=24; f=$(( $1 * w / $2 )); [ "$f" -gt "$w" ] && f=$w
  i=0; s=; while [ $i -lt $f ]; do s="$s━"; i=$((i+1)); done
  e=; while [ $i -lt $w ]; do e="$e─"; i=$((i+1)); done
  printf '\r\033[K  %s%s%s %sdefuddle v%s%s  %s%s%s%s%s  %3d%%  %s%s/%s MB%s' \
    "$C" "$3" "$N" "$B" "$version" "$N" "$C" "$s" "$D" "$e" "$N" $(( $1 * 100 / $2 )) "$D" "$(human "$1")" "$(human "$2")" "$N"
}

out="$TMP/$asset"
if [ -n "$TTY" ] && [ -n "$HAVE_CURL" ]; then
  total=$(curl -fsSLI "$base/$asset" 2>/dev/null | tr -d '\r' | awk 'tolower($1)=="content-length:"{n=$2} END{print n+0}')
  curl -fsSL --retry 2 -o "$out" "$base/$asset" 2>"$TMP/err" & PID=$!
  printf '\033[?25l'
  k=0
  while kill -0 "$PID" 2>/dev/null; do
    k=$(( (k + 1) % 10 ))
    case $k in 0) fr=⠋;; 1) fr=⠙;; 2) fr=⠹;; 3) fr=⠸;; 4) fr=⠼;; 5) fr=⠴;; 6) fr=⠦;; 7) fr=⠧;; 8) fr=⠇;; *) fr=⠏;; esac
    n=0; [ -f "$out" ] && n=$(wc -c < "$out"); n=$((n+0))
    if [ "${total:-0}" -gt 0 ]; then bar "$n" "$total" "$fr"
    else printf '\r\033[K  %s%s%s downloading defuddle v%s  %s%s MB%s' "$C" "$fr" "$N" "$version" "$D" "$(human "$n")" "$N"; fi
    sleep 0.1 2>/dev/null || sleep 1
  done
  wait "$PID" || { PID=; die "download failed: $base/$asset ($(cat "$TMP/err"))"; }
  PID=
  printf '\r\033[K\033[?25h'
else
  info "downloading $asset v$version…"
  fetch "$base/$asset" "$out" || die "download failed: $base/$asset"
fi
ok "downloaded ${B}defuddle v$version${N} ${D}($(human "$(wc -c < "$out")") MB)${N}"

# ── verify ───────────────────────────────────────────────────────────────
fetch "$base/SHA256SUMS" "$TMP/SHA256SUMS" || die "could not fetch SHA256SUMS"
want=$(awk -v a="$asset" '$2==a || $2=="*"a {print $1}' "$TMP/SHA256SUMS")
if command -v sha256sum >/dev/null 2>&1; then got=$(sha256sum "$out" | awk '{print $1}')
elif command -v shasum >/dev/null 2>&1; then got=$(shasum -a 256 "$out" | awk '{print $1}')
else die "sha256sum or shasum is required"; fi
[ -n "$want" ] && [ "$want" = "$got" ] || die "checksum mismatch for $asset"
ok "checksum verified"

# ── install ──────────────────────────────────────────────────────────────
mkdir -p "$INSTALL_DIR" || die "cannot create $INSTALL_DIR"
chmod +x "$out"
mv -f "$out" "$INSTALL_DIR/.defuddle.tmp" && mv -f "$INSTALL_DIR/.defuddle.tmp" "$INSTALL_DIR/defuddle" \
  || die "cannot write to $INSTALL_DIR"
ok "installed to ${C}$INSTALL_DIR/defuddle${N}"

if [ -n "$libc" ] && ! ls /usr/lib/libstdc++.so.6 /lib/libstdc++.so.6 >/dev/null 2>&1; then
  printf '\n  %s!%s musl needs libstdc++ — run: %sapk add libstdc++ libgcc%s\n' "$R" "$N" "$B" "$N"
fi

case ":$PATH:" in
  *":$INSTALL_DIR:"*) ;;
  *) printf '\n  %s!%s %s is not on your PATH. Add it:\n    %sexport PATH="%s:$PATH"%s\n' \
       "$R" "$N" "$INSTALL_DIR" "$B" "$INSTALL_DIR" "$N" ;;
esac

printf '\n  %sTry it:%s  defuddle parse https://example.com --md\n' "$B" "$N"
printf '  %sUpdates:%s checked daily in the background %s(DEFUDDLE_NO_UPDATE=1 to disable)%s\n' "$B" "$N" "$D" "$N"
printf '\n  %sTip:%s give your AI agent the defuddle skill %s(recommended)%s:\n' "$B" "$N" "$D" "$N"
printf '    %snpx skills add https://github.com/obsidianmd/obsidian-skills --skill defuddle%s\n\n' "$C" "$N"
