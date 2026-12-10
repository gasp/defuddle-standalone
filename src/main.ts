// Standalone defuddle entry point: the upstream CLI plus daily self-update.
// @ts-ignore - upstream CJS module; imported by path because its exports map hides dist/cli.js
import { createProgram } from "../node_modules/defuddle/dist/cli.js";
import { spawn } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync, appendFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

// Injected by scripts/build.sh (--define). Absent in dev runs.
declare const DEFUDDLE_VERSION: string;
declare const DEFUDDLE_ASSET: string;
const VERSION = typeof DEFUDDLE_VERSION !== "undefined" ? DEFUDDLE_VERSION : "dev";
const ASSET = typeof DEFUDDLE_ASSET !== "undefined" ? DEFUDDLE_ASSET : "";

const REPO = "gasp/defuddle-standalone";
const RELEASE_API = process.env.DEFUDDLE_UPDATE_URL || `https://api.github.com/repos/${REPO}/releases/latest`;
const DAY_MS = 24 * 60 * 60 * 1000;
const CACHE = join(process.env.XDG_CACHE_HOME || join(homedir(), ".cache"), "defuddle-standalone");
const LAST_CHECK = join(CACHE, "last-check");
const NOTICE = join(CACHE, "updated");
const LOG = join(CACHE, "update.log");

const dim = (s: string) => (process.stderr.isTTY && !process.env.NO_COLOR ? `\x1b[2m${s}\x1b[22m` : s);

function newer(a: string, b: string): boolean {
  const p = (v: string) => v.replace(/^v/, "").split("-")[0].split(".").map((n) => parseInt(n, 10) || 0);
  const [x, y] = [p(a), p(b)];
  for (let i = 0; i < 3; i++) if ((x[i] ?? 0) !== (y[i] ?? 0)) return (x[i] ?? 0) > (y[i] ?? 0);
  return false;
}

async function update(verbose: boolean): Promise<boolean> {
  const say = (m: string) => verbose && console.error(m);
  mkdirSync(CACHE, { recursive: true });
  writeFileSync(LAST_CHECK, String(Date.now()));
  if (!ASSET) throw new Error("this build does not support self-update (dev build)");

  const headers = { "User-Agent": "defuddle-standalone", Accept: "application/vnd.github+json" };
  const res = await fetch(RELEASE_API, { headers, signal: AbortSignal.timeout(10_000) });
  if (!res.ok) throw new Error(`release check failed: HTTP ${res.status}`);
  const rel = (await res.json()) as { tag_name: string; assets: { name: string; browser_download_url: string }[] };
  const latest = rel.tag_name.replace(/^v/, "");
  if (!newer(latest, VERSION)) {
    say(`defuddle ${VERSION} is up to date`);
    return false;
  }

  const url = (name: string) => {
    const a = rel.assets.find((x) => x.name === name);
    if (!a) throw new Error(`release ${rel.tag_name} has no asset ${name}`);
    return a.browser_download_url;
  };
  say(`updating defuddle ${VERSION} → ${latest}…`);
  const sums = await (await fetch(url("SHA256SUMS"), { headers, signal: AbortSignal.timeout(30_000) })).text();
  const want = sums.split("\n").map((l) => l.trim().split(/\s+\*?/)).find(([, n]) => n === ASSET)?.[0];
  if (!want) throw new Error(`no checksum for ${ASSET}`);

  const bin = await fetch(url(ASSET), { headers, signal: AbortSignal.timeout(15 * 60_000) });
  if (!bin.ok) throw new Error(`download failed: HTTP ${bin.status}`);
  const buf = new Uint8Array(await bin.arrayBuffer());
  const got = new Bun.CryptoHasher("sha256").update(buf).digest("hex");
  if (got !== want) throw new Error(`checksum mismatch for ${ASSET}`);

  const exe = realpathSync(process.execPath);
  const tmp = join(dirname(exe), `.defuddle.new-${process.pid}`);
  try {
    writeFileSync(tmp, buf);
    chmodSync(tmp, 0o755);
    renameSync(tmp, exe); // atomic swap; the running process keeps its old inode
  } catch (e) {
    rmSync(tmp, { force: true });
    throw e;
  }
  writeFileSync(NOTICE, `${VERSION} → ${latest}`);
  say(`defuddle updated ${VERSION} → ${latest}`);
  return true;
}

function maybeBackgroundUpdate() {
  if (!ASSET || process.env.DEFUDDLE_NO_UPDATE || process.env.CI) return;
  try {
    const last = existsSync(LAST_CHECK) ? Number(readFileSync(LAST_CHECK, "utf8")) || 0 : 0;
    if (Date.now() - last < DAY_MS) return;
    mkdirSync(CACHE, { recursive: true });
    writeFileSync(LAST_CHECK, String(Date.now())); // claim the slot before spawning
    spawn(process.execPath, ["__update"], { detached: true, stdio: "ignore" }).unref();
  } catch {
    /* never break the CLI over an update check */
  }
}

function showUpdateNotice() {
  try {
    if (!existsSync(NOTICE)) return;
    const msg = readFileSync(NOTICE, "utf8").trim();
    rmSync(NOTICE, { force: true });
    if (process.stderr.isTTY) console.error(dim(`defuddle updated ${msg}`));
  } catch {}
}

const cmd = process.argv[2];
if (cmd === "__update") {
  try {
    await update(false);
  } catch (e) {
    try {
      appendFileSync(LOG, `${new Date().toISOString()} ${e instanceof Error ? e.message : e}\n`);
    } catch {}
  }
  process.exit(0);
} else if (cmd === "self-update") {
  try {
    await update(true);
    process.exit(0);
  } catch (e) {
    console.error(`self-update failed: ${e instanceof Error ? e.message : e}`);
    process.exit(1);
  }
} else if ((cmd === "-V" || cmd === "--version") && VERSION !== "dev") {
  showUpdateNotice();
  console.log(VERSION); // embedded build version (commander would print upstream's package.json)
  maybeBackgroundUpdate();
} else {
  showUpdateNotice();
  maybeBackgroundUpdate();
  const program = createProgram();
  program
    .addHelpText(
      "after",
      `\nStandalone build ${VERSION}: updates are checked daily in the background.\n` +
        `  defuddle self-update     update now\n  DEFUDDLE_NO_UPDATE=1     disable automatic updates\n`,
    )
    .parse();
}
