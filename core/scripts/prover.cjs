#!/usr/bin/env node
// prover.cjs <subcommand> …   The test prover's worktree actions (agents/test-prover.md). Every write the
// prover makes goes through here, into a throwaway worktree, never into the tree it was opened on.
//
//   open  --tree <dir> [--root <dir>]                           → {"worktree", "id", "ignored", "stale_removed"}
//   run   --worktree <dir> --cmd <command> [--timeout <s>] [--touch <file>]
//                                                               → {"exit", "seconds", "timed_out", "tail", "left_running", "git_dir_changed"}
//   try   --worktree <dir> --patch <file> --cmd <command> --timeout <s>
//                       → {"applied", "result": "killed|survived|not_run", "reason", "exit", "seconds", "timed_out", "tail", "clean", "left_running", "git_dir_changed"}
//   close --worktree <dir>                                      → {"removed": true}; a locked worktree, or one without a record, is left alone
//
// Each prints one JSON object. Exit 0, also when the action failed ({"error": …}); exit 2 for wrong usage,
// including a --worktree that is not a linked git worktree at <tree>/.claude/worktrees/prover-<id> (real path).
//
// open: removes stale prover worktrees of the tree (below), writes the marker .claude/worktrees/.prover-<id>.json,
// then `git worktree add --detach` at HEAD, applies `git diff HEAD --binary`, copies every untracked,
// non-ignored file, stages the result in the worktree's own index (the clean state), writes the owner record
// <worktree git dir>/prover.json and deletes the marker. The marker covers a crash between add and record: it
// says "gitdir": null until add returns, then the worktree's git dir, so it only ever names what add created.
// Then, when <root>/.claude/project.md exists, it copies project.md, project/, scripts/ and hooks/lib/ from
// <root>/.claude/, each only when the worktree lacks it: a tree that ignores .claude/ would leave the Tests
// command without the scripts it calls. --root is the session root, default two folders above this script.
// They are no part of the clean state's index, and a mutant still cannot touch .claude/.
// It creates .claude/worktrees/.gitignore holding `*` when that file is absent, so the owner's `git status`
// does not change; an existing one is never touched, and "ignored" says whether git ignores the worktree.
// It refuses a .claude or .claude/worktrees that is a symlink (it would write outside the tree). Nothing
// else in the owner's repo is written. Repo hooks are off for every git call
// (core.hooksPath=/dev/null). The worktree shares the main repo's git dir, so a command run in it (a setup's
// install script, a git-hooks manager) can rewrite the owner's hooks or config: open records a fingerprint of
// the common git dir's hooks/ entries and config, by content (a rewrite with the same bytes is no change), and
// each run and try reports "git_dir_changed": true, with "git_dir_changes" naming each entry added, removed or
// changed, when it differs from the fingerprint the previous call left; then it records the new one. Not seen:
// a core.hooksPath outside the git dir is not watched, and a write by another session during the call is
// reported as if the call made it.
//
// Owner: the script runs once per subcommand from an agent's Bash tool, so its own pid and its shell's are
// dead as soon as it returns. The owner is the nearest ancestor that is not a shell or a wrapper (bash,
// sh, env, timeout, bwrap…): the Claude Code session that runs the agent. It is recorded with its start
// time (a reused pid is not the owner). A session can outlive an agent that was stopped mid-run, so run
// and try also refresh a heartbeat (every 30 s while a command runs; every subcommand beats once). A
// worktree is stale when its owner is gone or its heartbeat is older than LEASE_MS; the next open removes it. Only a worktree named
// prover-<8 hex> whose .git points at the git dir its record or marker names is ever removed, never a locked one:
// .claude/worktrees/ is shared with Claude Code's own worktrees and with anything a person puts there.
//
// run: `bash -c <command>` in the worktree, stdin closed, in its own process group, its environment tagged
// PROVER_RUN=<id>-<nonce>. On timeout the group gets SIGTERM, then SIGKILL. After any exit the group is killed
// and waited for, and on Linux every process carrying this worktree's tag is killed too (the tag survives
// setsid and double forks; a process the prover did not start never carries it); left_running counts what
// still remains (want 0). The same sweep runs before a command, and before open removes a stale worktree.
// --touch <file> (a file in the worktree, by the same path rules as a patch, never through a symlink) sets that
// file's mtime to now before the command and changes nothing else: a compiled stack then rebuilds as it will for
// a mutant, so the prover's calibration run includes one rebuild (acceptance, 2026-12-14: a warm .NET baseline
// was below one recompile, and a try that timed out counted as killed). The clean state compares content only.
//
// try: first restores a worktree a dead run or an earlier run left unclean, so every result, a refusal
// included, reports the state after that restore. It refuses (not_run) a patch that names a path outside
// the worktree, under .claude/ or .git, or through a symlinked folder, and one that does not apply. The first try records the untracked, non-ignored files, with
// their content (written to the object store to restore from), as part of the clean state (the setup may have
// made some). Before applying, the files the patch will create go into
// the record (pending), so a later try can undo a run that died. Then it applies, runs, restores (index and
// files; created files and any untracked file beyond the recorded set are deleted, a recorded one rewritten
// from its blob) and verifies: clean is true only when the index, the files and the untracked files with
// their content match the clean state. Exit ≠ 0 or a timeout
// is killed, exit 0 survived. A restore that fails makes that try not_run and marks the worktree dirty:
// every later try refuses until close and a new open.
"use strict";
const fs = require("fs"), path = require("path"), cp = require("child_process"), crypto = require("crypto");
const ID_RE = /^prover-[0-9a-f]{8}$/; // the names open makes; nothing else is ever removed
const LEASE_MS = 60 * 60 * 1000, BEAT_MS = 30 * 1000, TAIL_LINES = 40, KEEP_BYTES = 256 * 1024, RUN_TIMEOUT_S = 900;
const WRAPPERS = new Set(["sh", "bash", "zsh", "dash", "ksh", "fish", "env", "timeout", "nohup", "bwrap", "sandbox-exec"]);
const USAGE = "usage: prover.cjs open --tree <dir> [--root <dir>] | run --worktree <dir> --cmd <command> [--timeout <s>] [--touch <file>] | " +
  "try --worktree <dir> --patch <file> --cmd <command> --timeout <s> | close --worktree <dir>";
// a git variable from the caller's environment would point every git call below at another repo
for (const k of ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", "GIT_PREFIX"]) delete process.env[k];

class Usage extends Error {}
const usage = (msg) => { throw new Usage(msg); };
function out(obj, code = 0) {
  try { fs.writeSync(1, JSON.stringify(obj) + "\n"); } catch (e) { /* the reader is gone (EPIPE): nobody to tell */ }
  process.exit(code);
}
const real = (p) => { try { return fs.realpathSync(p); } catch (e) { return null; } };
const lstat = (p) => { try { return fs.lstatSync(p); } catch (e) { return null; } };

function git(cwd, args, input) {
  const r = cp.spawnSync("git", ["-c", "core.hooksPath=/dev/null", ...args], { cwd, input, maxBuffer: 1 << 30 });
  return { ok: r.status === 0, out: r.stdout ? r.stdout.toString() : "", buf: r.stdout, err: r.stderr ? r.stderr.toString().trim() : String(r.error || "") };
}
function worktreeEntries(tree) { // [{path (real), locked}], the main worktree first
  const r = git(tree, ["worktree", "list", "--porcelain"]), list = [];
  for (const l of r.out.split("\n")) {
    if (l.startsWith("worktree ")) { const p = l.slice(9); list.push({ path: real(p) || p, locked: false }); }
    else if ((l === "locked" || l.startsWith("locked ")) && list.length) list[list.length - 1].locked = true;
  }
  return list;
}
const worktreeList = (tree) => worktreeEntries(tree).map((e) => e.path);

// --- the worktree check: every subcommand that takes --worktree goes through it -------------------------
function resolveWorktree(arg) {
  if (!arg) usage("--worktree is required");
  const wt = real(arg);
  if (!wt) usage("--worktree " + arg + " does not exist");
  const parent = path.dirname(wt), dot = path.dirname(parent), tree = path.dirname(dot);
  if (!/^prover-[A-Za-z0-9._-]+$/.test(path.basename(wt)) || path.basename(parent) !== "worktrees" || path.basename(dot) !== ".claude")
    usage("refused: " + wt + " is not a <tree>/.claude/worktrees/prover-* folder");
  const top = git(tree, ["rev-parse", "--show-toplevel"]), wtop = git(wt, ["rev-parse", "--show-toplevel"]);
  if (!top.ok || real(top.out.trim()) !== tree) usage("refused: " + tree + " is not the top of a git work tree");
  if (!wtop.ok || real(wtop.out.trim()) !== wt) usage("refused: " + wt + " is not the top of a git worktree");
  const list = worktreeList(tree);
  if (!list.includes(wt) || list[0] === wt) usage("refused: " + wt + " is not a linked worktree of " + tree);
  return { wt, tree };
}

// --- owner record, heartbeat, lock ---------------------------------------------------------------------
function procInfo(pid) { // {ppid, comm, start} or null when the process is gone
  try {
    const s = fs.readFileSync("/proc/" + pid + "/stat", "utf8"), i = s.lastIndexOf(")"), f = s.slice(i + 2).split(" ");
    return { ppid: Number(f[1]), comm: s.slice(s.indexOf("(") + 1, i), start: f[19] };
  } catch (e) { /* no /proc (macOS) or gone: ask ps */ }
  const ps = (o) => { const r = cp.spawnSync("ps", ["-o", o + "=", "-p", String(pid)], { encoding: "utf8" }); return r.status === 0 ? r.stdout.trim() : ""; };
  const ppid = ps("ppid");
  return ppid ? { ppid: Number(ppid), comm: path.basename(ps("comm")), start: ps("lstart") } : null;
}
function findOwner() {
  let pid = process.ppid;
  for (let n = 0; n < 32 && pid > 1; n++) {
    const p = procInfo(pid);
    if (!p) break;
    if (!WRAPPERS.has(p.comm)) return { pid, start: p.start, comm: p.comm };
    pid = p.ppid;
  }
  const p = procInfo(pid);
  return { pid, start: p ? p.start : "", comm: p ? p.comm : "" };
}
const alive = (o) => { if (!o || !o.pid) return false; const p = procInfo(o.pid); return !!p && (!o.start || p.start === o.start); };
const adminDir = (wt) => { const r = git(wt, ["rev-parse", "--absolute-git-dir"]); return r.ok ? r.out.trim() : null; };
function readRecord(wt) { try { return JSON.parse(fs.readFileSync(path.join(adminDir(wt), "prover.json"), "utf8")); } catch (e) { return null; } }
function writeRecord(wt, rec) {
  const f = path.join(adminDir(wt), "prover.json");
  fs.writeFileSync(f + ".tmp", JSON.stringify(rec) + "\n"); fs.renameSync(f + ".tmp", f);
}
function updateRecord(wt, fn) { // read fresh, change, write; null when there is no record
  const rec = readRecord(wt);
  if (!rec) return null;
  fn(rec);
  try { writeRecord(wt, rec); } catch (e) { /* removed under us */ }
  return rec;
}
const beat = (wt) => updateRecord(wt, (r) => { r.heartbeat = Date.now(); });
function gitDirPrint(wt) { // the shared git dir's config and hooks/ entries: {name: "<sha1 of the content>" | "l:<target>" | "d"}
  const r = git(wt, ["rev-parse", "--git-common-dir"]);
  if (!r.ok) return {};
  const dir = path.resolve(wt, r.out.trim()), p = {}, st = (f) => {
    const s = lstat(f);
    if (!s) return null;
    if (s.isSymbolicLink()) return "l:" + fs.readlinkSync(f);
    if (!s.isFile()) return "d";
    try { return crypto.createHash("sha1").update(fs.readFileSync(f)).digest("hex"); } catch (e) { return "unreadable"; }
  };
  p.config = st(path.join(dir, "config"));
  let names = []; try { names = fs.readdirSync(path.join(dir, "hooks")); } catch (e) { /* no hooks folder */ }
  for (const n of names) p["hooks/" + n] = st(path.join(dir, "hooks", n));
  return p;
}
function gitDirReport(wt) { // {git_dir_changed, git_dir_changes?} against the fingerprint the previous call left; records the new one
  const rec = readRecord(wt), was = (rec && rec.git_dir) || null;
  if (!was) return { git_dir_changed: null };
  const now = gitDirPrint(wt), ch = [];
  updateRecord(wt, (r) => { r.git_dir = now; });
  for (const k of new Set([...Object.keys(was), ...Object.keys(now)]))
    if (was[k] !== now[k]) ch.push(k + (was[k] == null ? " added" : now[k] == null ? " removed" : " changed"));
  return ch.length ? { git_dir_changed: true, git_dir_changes: ch } : { git_dir_changed: false };
}
const markerPath = (base, id) => path.join(base, ".prover-" + id + ".json");
function readJson(f) { try { return JSON.parse(fs.readFileSync(f, "utf8")); } catch (e) { return null; } }

let lockFile = null;
function lock(wt) { // one subcommand at a time per worktree: an agent may send two Bash calls at once
  const f = path.join(adminDir(wt), "prover.lock"), me = JSON.stringify({ pid: process.pid, start: (procInfo(process.pid) || {}).start || "" });
  for (let i = 0; i < 2; i++) {
    try { fs.writeFileSync(f, me, { flag: "wx" }); lockFile = f; return; } catch (e) { if (e.code !== "EEXIST") throw e; }
    let holder = null; try { holder = JSON.parse(fs.readFileSync(f, "utf8")); } catch (e) { /* half-written: treat as gone */ }
    if (holder && alive(holder)) out({ error: "busy: prover.cjs pid " + holder.pid + " is using this worktree" });
    try { fs.unlinkSync(f); } catch (e) { /* raced */ }
  }
  out({ error: "busy: could not take the worktree lock" });
}
process.on("exit", () => { if (lockFile) try { fs.unlinkSync(lockFile); } catch (e) { /* worktree removed */ } });

// --- stale worktrees -----------------------------------------------------------------------------------
function gitdirOf(wt) { // the git dir a worktree's .git file points at (real path when it exists), or null
  const f = path.join(wt, ".git"), st = lstat(f);
  if (!st || !st.isFile()) return null;
  let m; try { m = fs.readFileSync(f, "utf8").match(/^gitdir: (.+)$/m); } catch (e) { return null; }
  if (!m) return null;
  const g = path.resolve(wt, m[1].trim());
  return real(g) || g;
}
function judge(wt, base, registered) { // null = keep; {why, dir} = stale: dir false means only the marker goes
  const id = path.basename(wt).slice("prover-".length), gd = gitdirOf(wt);
  const rec = registered ? readRecord(wt) : null; // an unregistered folder would resolve to the owner's .git
  if (rec && rec.id === id && (!rec.gitdir || rec.gitdir === gd)) {
    if (!alive(rec.owner)) return { why: "owner process " + (rec.owner && rec.owner.pid) + " is gone", dir: true };
    if (Date.now() - (rec.heartbeat || 0) > LEASE_MS) return { why: "no heartbeat for " + LEASE_MS / 60000 + " minutes", dir: true };
    return null;
  }
  const m = readJson(markerPath(base, id));
  if (!m) return null; // neither record nor marker: not ours, never removed
  let why = null;
  if (!alive(m.owner)) why = "open was interrupted (marker owner " + (m.owner && m.owner.pid) + " is gone)";
  else if (Date.now() - (m.created || 0) > LEASE_MS) why = "open was interrupted (marker older than " + LEASE_MS / 60000 + " minutes)";
  if (!why) return null;
  return { why, dir: !!m.gitdir && m.gitdir === gd }; // the folder goes only when it is the worktree add created
}
function removeDir(base, wt) { // only a real folder named prover-<8 hex> directly in <tree>/.claude/worktrees
  const st = lstat(wt);
  if (st && st.isDirectory() && !st.isSymbolicLink() && path.dirname(wt) === base && ID_RE.test(path.basename(wt))) fs.rmSync(wt, { recursive: true, force: true });
}
function removeStale(tree, base) {
  const removed = [], entries = worktreeEntries(tree).slice(1), registered = entries.map((e) => e.path);
  const drop = (wt, verdict, isRegistered) => {
    const id = path.basename(wt).slice("prover-".length);
    if (verdict.dir) {
      sweep(id); // a test the dead run left running
      if (isRegistered) {
        const r = git(tree, ["worktree", "remove", "--force", wt]); // never --force twice: a lock taken meanwhile stays
        if (!r.ok && worktreeList(tree).includes(wt)) return; // git kept it (locked that instant): so do we, as close does
      }
      removeDir(base, wt);
      removed.push({ worktree: wt, reason: verdict.why });
    }
    try { fs.unlinkSync(markerPath(base, id)); } catch (e) { /* none */ }
  };
  for (const e of entries) {
    if (path.dirname(e.path) !== base || !ID_RE.test(path.basename(e.path)) || e.locked || !lstat(e.path)) continue;
    const v = judge(e.path, base, true);
    if (v) drop(e.path, v, true);
  }
  for (const name of fs.readdirSync(base)) {
    const wt = path.join(base, name), st = lstat(wt);
    if (ID_RE.test(name) && st && st.isDirectory() && !st.isSymbolicLink() && !registered.includes(wt)) { // a crash before git registered it
      const v = judge(wt, base, false);
      if (v) drop(wt, v, false);
    }
    const m = name.match(/^\.prover-([0-9a-f]{8})\.json$/); // a marker whose folder never appeared
    if (m && !lstat(path.join(base, "prover-" + m[1])) && judge(path.join(base, "prover-" + m[1]), base, false)) {
      try { fs.unlinkSync(wt); } catch (e) { /* raced */ }
    }
  }
  git(tree, ["worktree", "prune"]);
  return removed;
}

// --- open ----------------------------------------------------------------------------------------------
function ensureIgnored(base) { // a self-ignoring .gitignore keeps the owner's `git status` unchanged; never overwritten
  const f = path.join(base, ".gitignore");
  if (!lstat(f)) fs.writeFileSync(f, "*\n", { flag: "wx" });
}
function copyUntracked(tree, wt) {
  const ls = git(tree, ["ls-files", "--others", "--exclude-standard", "-z"]);
  if (!ls.ok) throw new Error("git ls-files: " + ls.err);
  let n = 0;
  for (const rel of ls.out.split("\0").filter(Boolean)) {
    if (rel.startsWith(".claude/worktrees/")) continue;
    const src = path.join(tree, rel), dst = path.join(wt, rel), st = lstat(src);
    if (!st) continue;
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    if (st.isSymbolicLink()) fs.symlinkSync(fs.readlinkSync(src), dst);
    else if (st.isFile()) { fs.copyFileSync(src, dst); fs.chmodSync(dst, st.mode & 0o7777); }
    else continue;
    n++;
  }
  return n;
}
const HARNESS_FILES = ["project.md", "project", "scripts", "hooks/lib"]; // what a Tests command and its scripts read under .claude/
function copyHarness(root, wt) { // <root>/.claude/'s HARNESS_FILES into <wt>/.claude/, each only when missing there
  const from = path.join(root, ".claude"), to = path.join(wt, ".claude");
  if (!lstat(path.join(from, "project.md"))) return;
  // links are copied as what they point at: one left as a link could lead a test back to the owner's files.
  // Left out: a dangling one, one to a folder that holds it (inside: the folders being copied) or that holds
  // this worktree, and one into a .claude/worktrees, whose worktrees are no harness files
  const holds = (d, p) => { const rel = path.relative(d, p); return rel !== ".." && !rel.startsWith("../"); }; // d is p, or above it
  const worktrees = [path.dirname(wt), real(path.join(from, "worktrees"))].filter(Boolean);
  const copy = (src, dst, inside) => {
    const r = real(src), st = r && fs.statSync(r);
    if (!st || worktrees.some((d) => holds(d, r))) return;
    if (st.isFile()) { fs.mkdirSync(path.dirname(dst), { recursive: true }); fs.copyFileSync(r, dst); return; }
    if (!st.isDirectory() || [wt, ...inside].some((p) => holds(r, p))) return;
    fs.mkdirSync(dst, { recursive: true });
    for (const n of fs.readdirSync(r)) copy(path.join(r, n), path.join(dst, n), [...inside, r]);
  };
  for (const rel of HARNESS_FILES) {
    const dst = path.join(to, rel), parent = lstat(path.dirname(dst));
    if (lstat(dst) || (parent && !parent.isDirectory())) continue; // never through a linked .claude/ or hooks/
    copy(path.join(from, rel), dst, []);
  }
}
function open(a) {
  if (!a.tree) usage("--tree is required");
  const root = a.root === undefined ? path.resolve(__dirname, "..", "..") : real(a.root);
  if (!root) usage("--root " + a.root + " does not exist");
  const tree = real(a.tree);
  if (!tree) usage("--tree " + a.tree + " does not exist");
  if (/\/\.claude\/worktrees\/prover-[^/]*(\/|$)/.test(tree + "/")) usage("refused: " + tree + " is inside a prover worktree");
  const top = git(tree, ["rev-parse", "--show-toplevel"]);
  if (!top.ok || real(top.out.trim()) !== tree) usage("refused: " + tree + " is not the top of a git work tree");
  const head = git(tree, ["rev-parse", "--verify", "HEAD^{commit}"]);
  if (!head.ok) out({ error: "no commit to start from: " + head.err });
  const dot = path.join(tree, ".claude"), base = path.join(dot, "worktrees");
  for (const d of [dot, base]) {
    const st = lstat(d);
    if (st && (st.isSymbolicLink() || !st.isDirectory())) usage("refused: " + d + " is a symbolic link or not a folder; open writes only inside <tree>/.claude/worktrees");
  }
  fs.mkdirSync(base, { recursive: true });
  if (real(base) !== base) usage("refused: " + base + " resolves to " + real(base) + ", outside the tree");
  ensureIgnored(base);
  const removed = removeStale(tree, base);
  const id = crypto.randomBytes(4).toString("hex"), wt = path.join(base, "prover-" + id), marker = markerPath(base, id), owner = findOwner();
  const created = Date.now();
  fs.writeFileSync(marker, JSON.stringify({ id, owner, created, gitdir: null }) + "\n", { flag: "wx" }); // nothing created yet
  const add = git(tree, ["worktree", "add", "--detach", "--quiet", wt, head.out.trim()]);
  if (!add.ok) { try { fs.unlinkSync(marker); } catch (e) { /* gone */ } out({ error: "git worktree add: " + add.err, stale_removed: removed }); }
  const gitdir = gitdirOf(wt);
  try {
    if (!gitdir) throw new Error("the new worktree has no .git file");
    fs.writeFileSync(marker, JSON.stringify({ id, owner, created, gitdir }) + "\n"); // now it names what add made
    const diff = git(tree, ["-c", "color.ui=false", "diff", "HEAD", "--binary", "--no-ext-diff", "--no-textconv", "--no-relative",
      "--ignore-submodules=all", "--src-prefix=a/", "--dst-prefix=b/"]);
    if (!diff.ok) throw new Error("git diff HEAD: " + diff.err);
    if (diff.buf.length) { const ap = git(wt, ["apply", "--binary", "--whitespace=nowarn", "-"], diff.buf); if (!ap.ok) throw new Error("applying the uncommitted diff: " + ap.err); }
    const copied = copyUntracked(tree, wt);
    const st = git(wt, ["add", "-A"]), t = git(wt, ["write-tree"]);
    if (!st.ok || !t.ok) throw new Error("recording the clean state: " + (st.err || t.err));
    writeRecord(wt, { id, tree, head: head.out.trim(), untracked_copied: copied, clean_tree: t.out.trim(), owner, gitdir, heartbeat: Date.now(), git_dir: gitDirPrint(wt) });
    copyHarness(root, wt);
    fs.unlinkSync(marker);
  } catch (e) {
    git(tree, ["worktree", "remove", "--force", wt]); removeDir(base, wt); git(tree, ["worktree", "prune"]);
    try { fs.unlinkSync(marker); } catch (e2) { /* gone */ }
    out({ error: "open failed, worktree removed: " + e.message, stale_removed: removed });
  }
  out({ worktree: wt, id, ignored: git(tree, ["check-ignore", "-q", path.relative(tree, wt)]).ok, stale_removed: removed });
}

// --- running a command ---------------------------------------------------------------------------------
let running = null; // the child's process group, for the signal handler
function groupAlive(pgid) { try { process.kill(-pgid, 0); return true; } catch (e) { return e.code === "EPERM"; } }
function signalGroup(pgid, sig) { try { process.kill(-pgid, sig); } catch (e) { /* already gone */ } }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function reapGroup(pgid) { // TERM, then KILL; true when the group is empty
  if (!groupAlive(pgid)) return true;
  signalGroup(pgid, "SIGTERM");
  for (let i = 0; i < 20 && groupAlive(pgid); i++) await sleep(50);
  if (groupAlive(pgid)) signalGroup(pgid, "SIGKILL");
  for (let i = 0; i < 60 && groupAlive(pgid); i++) await sleep(50);
  return !groupAlive(pgid);
}
function ancestors() { const a = new Set([process.pid]); for (let p = process.ppid, n = 0; p > 1 && n < 32; n++) { a.add(p); const i = procInfo(p); if (!i) break; p = i.ppid; } return a; }
function tagged(id) { // Linux: pids whose environment carries PROVER_RUN=<id>-…, a run of this worktree; never our own chain
  const pids = [], mine = ancestors(), needle = Buffer.from("\0PROVER_RUN=" + id + "-");
  let names = [];
  try { names = fs.readdirSync("/proc"); } catch (e) { return pids; }
  for (const n of names) {
    if (!/^\d+$/.test(n) || mine.has(Number(n))) continue;
    let env; try { env = fs.readFileSync("/proc/" + n + "/environ"); } catch (e) { continue; }
    if (Buffer.concat([Buffer.from([0]), env]).includes(needle)) pids.push(Number(n));
  }
  return pids;
}
function sweep(id) { // SIGKILL every tagged process of this worktree (one run at a time holds the lock: any other is an orphan); returns how many remain
  let pids = tagged(id);
  for (const p of pids) try { process.kill(p, "SIGKILL"); } catch (e) { /* gone */ }
  for (let i = 0; i < 20 && pids.length; i++) { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 50); pids = tagged(id); }
  return pids.length;
}
function tailOf(buf) {
  const text = buf.toString("utf8").replace(/\x1b\[[0-9;?]*[ -/]*[@-~]/g, "").replace(/\r\n/g, "\n");
  const lines = text.split("\n").map((l) => l.slice(l.lastIndexOf("\r") + 1));
  while (lines.length && lines[lines.length - 1] === "") lines.pop();
  return lines.slice(-TAIL_LINES).join("\n");
}
function exec(wt, cmd, timeoutS) {
  const id = path.basename(wt).slice("prover-".length), tag = id + "-" + crypto.randomBytes(4).toString("hex");
  sweep(id); // what a dead run left running must not race this one
  return new Promise((resolve) => {
    const t0 = process.hrtime.bigint();
    let buf = Buffer.alloc(0), timedOut = false;
    const keep = (d) => { buf = Buffer.concat([buf, d]); if (buf.length > KEEP_BYTES) buf = buf.subarray(buf.length - KEEP_BYTES); };
    const child = cp.spawn("bash", ["-c", cmd], { cwd: wt, detached: true, stdio: ["ignore", "pipe", "pipe"], env: { ...process.env, PROVER_RUN: tag } });
    running = child.pid;
    child.stdout.on("data", keep); child.stderr.on("data", keep);
    const timer = setTimeout(() => {
      timedOut = true; signalGroup(child.pid, "SIGTERM");
      setTimeout(() => signalGroup(child.pid, "SIGKILL"), 2000).unref();
    }, timeoutS * 1000);
    const beater = setInterval(() => beat(wt), BEAT_MS);
    let finished = false;
    const finish = async (code, sig, spawnErr) => {
      if (finished) return;
      finished = true;
      clearTimeout(timer); clearInterval(beater);
      const empty = child.pid ? await reapGroup(child.pid) : true;
      const strays = sweep(id);
      running = null;
      child.stdout.destroy(); child.stderr.destroy();
      if (spawnErr) keep(Buffer.from("\n" + String(spawnErr)));
      resolve({ exit: code, signal: sig || null, seconds: Number((Number(process.hrtime.bigint() - t0) / 1e9).toFixed(2)),
        timed_out: timedOut, tail: tailOf(buf), left_running: (empty ? 0 : 1) + strays });
    };
    child.on("error", (e) => finish(null, null, e));
    child.on("exit", (code, sig) => setTimeout(() => finish(code, sig), 50)); // let the pipes drain
  });
}
function seconds(v, name, fallback) {
  if (v === undefined) { if (fallback === undefined) usage("--" + name + " is required"); return fallback; }
  const n = Number(v);
  if (!(n > 0 && n <= 86400)) usage("--" + name + " must be a number of seconds, 0 < s ≤ 86400");
  return n;
}
async function run(a) {
  const { wt } = resolveWorktree(a.worktree);
  if (!a.cmd) usage("--cmd is required");
  const timeoutS = seconds(a.timeout, "timeout", RUN_TIMEOUT_S);
  let touch = null;
  if (a.touch !== undefined) {
    const why = unsafePath(wt, a.touch);
    if (why) usage("refused: --touch " + a.touch + ": " + why.replace(/^the patch /, "it "));
    touch = path.join(wt, a.touch);
    const st = lstat(touch);
    if (!st || !st.isFile()) usage("refused: --touch " + a.touch + " is not a file in the worktree");
  }
  lock(wt); beat(wt);
  if (touch) { const now = new Date(); fs.utimesSync(touch, now, now); }
  const r = await exec(wt, a.cmd, timeoutS);
  beat(wt);
  out({ exit: r.exit, ...(r.signal ? { signal: r.signal } : {}), seconds: r.seconds, timed_out: r.timed_out, tail: r.tail, left_running: r.left_running, ...gitDirReport(wt) });
}

// --- try -----------------------------------------------------------------------------------------------
function unquote(p) { return /^".*"$/.test(p) ? p.slice(1, -1).replace(/\\(["\\])/g, "$1") : p; }
function patchPaths(wt, patch) { // every path the patch names: git's own reading (numstat) and the header lines
  const paths = new Set();
  const ns = git(wt, ["apply", "--numstat", "-z", "-"], patch);
  if (!ns.ok) return { error: "the patch does not parse: " + ns.err.split("\n")[0] };
  const f = ns.out.split("\0");
  for (let i = 0; i < f.length; i++) {
    const m = f[i].match(/^(?:-|\d+)\t(?:-|\d+)\t(.*)$/s);
    if (!m) continue;
    if (m[1] === "") { paths.add(f[i + 1]); paths.add(f[i + 2]); i += 2; } else paths.add(m[1]);
  }
  for (const line of patch.toString("utf8").split("\n")) {
    let m = line.match(/^diff --git (\S+) (\S+)$/);
    if (m) { paths.add(m[1].replace(/^a\//, "")); paths.add(m[2].replace(/^b\//, "")); continue; }
    m = line.match(/^(?:---|\+\+\+) (.+?)(?:\t.*)?$/);
    if (m && m[1] !== "/dev/null") { paths.add(unquote(m[1]).replace(/^[ab]\//, "")); continue; }
    m = line.match(/^(?:rename|copy) (?:from|to) (.+)$/);
    if (m) paths.add(unquote(m[1]));
  }
  paths.delete(undefined); paths.delete("");
  return { list: [...paths] };
}
function unsafePath(wt, p) {
  const n = String(p).replace(/\\/g, "/");
  if (n.startsWith("/") || /^[A-Za-z]:/.test(n)) return "the patch names an absolute path: " + p;
  const segs = n.split("/").filter((s) => s !== "" && s !== ".");
  if (!segs.length) return "the patch names an empty path";
  if (segs.includes("..")) return "the patch names a path outside the worktree: " + p;
  if (segs.some((s) => s.toLowerCase() === ".claude")) return "the patch touches .claude/: " + p;
  if (segs.some((s) => s.toLowerCase() === ".git")) return "the patch touches .git: " + p;
  let cur = wt;
  for (const s of segs.slice(0, -1)) {
    cur = path.join(cur, s);
    const st = lstat(cur);
    if (!st) break;
    if (st.isSymbolicLink()) return "the patch writes through a symbolic link: " + p;
  }
  return null;
}
const tracked = (wt, p) => git(wt, ["ls-files", "--", ":(literal)" + p]).out.trim() !== "";
const untrackedNow = (wt) => git(wt, ["ls-files", "--others", "--exclude-standard", "-z"]).out.split("\0").filter(Boolean).sort();
function untrackedState(wt, write) { // {path: "<blob>:<mode>" | "l:<target>" | "d"}; write = keep the blobs to restore from
  const state = {}, files = [];
  for (const p of untrackedNow(wt)) {
    const f = path.join(wt, p), st = lstat(f);
    if (!st) continue;
    if (st.isSymbolicLink()) state[p] = "l:" + fs.readlinkSync(f);
    else if (st.isFile()) { files.push(p); state[p] = ":" + (st.mode & 0o777).toString(8); }
    else state[p] = "d";
  }
  if (files.length) {
    const h = git(wt, ["hash-object", "--no-filters", ...(write ? ["-w"] : []), "--stdin-paths"], files.join("\n") + "\n").out.split("\n");
    files.forEach((p, i) => { state[p] = (h[i] || "?") + state[p]; });
  }
  return state;
}
const sameState = (a, b) => { const ka = Object.keys(a).sort(), kb = Object.keys(b).sort(); return ka.join("\0") === kb.join("\0") && ka.every((k) => a[k] === b[k]); };
function isClean(wt, rec, created) {
  const t = git(wt, ["write-tree"]);
  if (!t.ok || t.out.trim() !== rec.clean_tree) return false;
  if (!git(wt, ["diff", "--quiet", "--no-ext-diff"]).ok) return false;
  if (rec.untracked && !sameState(untrackedState(wt, false), rec.untracked)) return false;
  return created.every((p) => tracked(wt, p) || !lstat(path.join(wt, p)));
}
function removeInside(wt, rel) { // a file or folder inside the worktree, then its parents while empty
  const f = path.join(wt, rel);
  if (!f.startsWith(wt + "/")) return;
  try { fs.rmSync(f, { recursive: true, force: true }); } catch (e) { return; } // isClean reports what stays
  for (let d = path.dirname(f); d.startsWith(wt + "/"); d = path.dirname(d)) { try { fs.rmdirSync(d); } catch (e) { break; } }
}
function restore(wt, rec, created) {
  if (git(wt, ["write-tree"]).out.trim() !== rec.clean_tree) git(wt, ["read-tree", rec.clean_tree]);
  git(wt, ["restore", "--worktree", "--quiet", "--", ":/"]);
  for (const p of created) if (!unsafePath(wt, p) && !tracked(wt, p)) removeInside(wt, p);
  if (!rec.untracked) return;
  const now = untrackedState(wt, false);
  for (const p of Object.keys(now)) if (!(p in rec.untracked)) removeInside(wt, p);
  for (const [p, v] of Object.entries(rec.untracked)) { // a recorded file the patch or the test changed: back from its blob
    if (now[p] === v || v === "d") continue;
    const f = path.join(wt, p);
    try {
      if (lstat(f)) fs.rmSync(f, { recursive: true, force: true });
      fs.mkdirSync(path.dirname(f), { recursive: true });
      if (v.startsWith("l:")) fs.symlinkSync(v.slice(2), f);
      else { const [sha, mode] = v.split(":"); fs.writeFileSync(f, git(wt, ["cat-file", "blob", sha]).buf); fs.chmodSync(f, parseInt(mode, 8)); }
    } catch (e) { /* isClean reports what stays */ }
  }
}
let applied = null; // {wt, created} while a mutant is in the worktree, for the signal handler
function settle(wt, created) { // restore, verify, and record the outcome: true when clean
  const rec = readRecord(wt);
  restore(wt, rec, created);
  const clean = isClean(wt, rec, created);
  updateRecord(wt, (r) => { if (clean) delete r.pending; else r.dirty = "the restore did not reach the clean state"; });
  return clean;
}
async function tryMutant(a) {
  const { wt } = resolveWorktree(a.worktree);
  if (!a.patch) usage("--patch is required");
  if (!a.cmd) usage("--cmd is required");
  const timeoutS = seconds(a.timeout, "timeout");
  if (!readRecord(wt) || !readRecord(wt).clean_tree) out({ error: "no prover record in this worktree: make it with prover.cjs open" });
  lock(wt); beat(wt);
  const notRun = (reason, clean) => out({ applied: false, result: "not_run", reason, exit: null, seconds: 0, timed_out: false, tail: "", clean });
  let rec = readRecord(wt);
  if (rec.dirty) notRun("the worktree could not be restored earlier (" + rec.dirty + "): close it and open a new one", false);
  const pending = rec.pending || []; // the files a run that died had created; settled before a refusal is judged
  if (pending.length || !isClean(wt, rec, [])) {
    if (!settle(wt, pending)) notRun("the worktree is not in its clean state and could not be restored: close it and open a new one", false);
    rec = readRecord(wt);
  }
  let patch;
  try { patch = fs.readFileSync(a.patch); } catch (e) { notRun("the patch file cannot be read: " + e.message, isClean(wt, rec, [])); }
  const pp = patchPaths(wt, patch);
  if (pp.error) notRun(pp.error, isClean(wt, rec, []));
  for (const p of pp.list) { const why = unsafePath(wt, p); if (why) notRun(why, isClean(wt, rec, [])); }
  if (!rec.untracked) rec = updateRecord(wt, (r) => { r.untracked = untrackedState(wt, true); }); // the clean state, setup included
  const chk = git(wt, ["apply", "--check", "-"], patch);
  if (!chk.ok) notRun("the patch does not apply: " + chk.err.split("\n")[0], isClean(wt, rec, []));
  const created = pp.list.filter((p) => !lstat(path.join(wt, p)));
  updateRecord(wt, (r) => { r.pending = created; }); // before the apply: a run that dies is undone by the next try
  applied = { wt, created };
  const ap = git(wt, ["apply", "-"], patch);
  if (!ap.ok) { const clean = settle(wt, created); applied = null; notRun("the patch does not apply: " + ap.err.split("\n")[0], clean); }
  const r = await exec(wt, a.cmd, timeoutS);
  const clean = settle(wt, created); applied = null;
  beat(wt);
  if (!clean) out({ applied: true, result: "not_run", reason: "the worktree could not be restored after the run: close it and open a new one", exit: null, seconds: 0, timed_out: false, tail: "", clean: false, ...gitDirReport(wt) });
  const killed = r.timed_out || r.exit !== 0;
  const reason = r.timed_out ? "timed out after " + timeoutS + " s" : killed ? "the tests failed (exit " + (r.exit === null ? r.signal : r.exit) + ")" : "the tests passed with the mutant";
  out({ applied: true, result: killed ? "killed" : "survived", reason, exit: r.exit, ...(r.signal ? { signal: r.signal } : {}), seconds: r.seconds,
    timed_out: r.timed_out, tail: r.tail, clean, left_running: r.left_running, ...gitDirReport(wt) });
}

// --- close ---------------------------------------------------------------------------------------------
function close(a) {
  const { wt, tree } = resolveWorktree(a.worktree);
  lock(wt); beat(wt);
  if (!readRecord(wt)) out({ removed: false, error: "no prover record: open did not make this worktree, left alone" });
  if (worktreeEntries(tree).some((e) => e.path === wt && e.locked)) out({ removed: false, error: "the worktree is locked: left alone (git worktree unlock it first)" });
  sweep(path.basename(wt).slice("prover-".length));
  const r = git(tree, ["worktree", "remove", "--force", wt]); // never --force twice: a locked worktree stays
  if (!r.ok && worktreeList(tree).includes(wt)) out({ removed: false, error: r.err || "git worktree remove failed" }); // git kept it: so do we
  lockFile = null;
  removeDir(path.join(tree, ".claude", "worktrees"), wt);
  git(tree, ["worktree", "prune"]);
  const gone = !lstat(wt) && !worktreeList(tree).includes(wt);
  out(gone ? { removed: true } : { removed: false, error: r.err || "the worktree is still there" });
}

// a stopped prover must not leave a mutant or a running test behind
for (const sig of ["SIGTERM", "SIGINT", "SIGHUP"]) {
  process.on(sig, () => {
    if (running) signalGroup(running, "SIGKILL");
    let clean = null;
    if (applied) { try { clean = settle(applied.wt, applied.created); } catch (e) { clean = false; } }
    out({ error: "interrupted by " + sig, ...(clean === null ? {} : { clean }) }, 1);
  });
}

async function main() {
  const [sub, ...rest] = process.argv.slice(2), a = {};
  for (let i = 0; i < rest.length; i += 2) {
    if (!/^--[a-z]+$/.test(rest[i])) usage("unexpected argument " + rest[i]);
    if (i + 1 >= rest.length) usage(rest[i] + " needs a value");
    a[rest[i].slice(2)] = rest[i + 1];
  }
  const subs = { open, run, try: tryMutant, close };
  if (!Object.prototype.hasOwnProperty.call(subs, sub)) usage("unknown subcommand " + (sub || "(none)"));
  await subs[sub](a);
}
main().catch((e) => {
  if (e instanceof Usage) out({ error: e.message, usage: USAGE }, 2);
  out({ error: String((e && e.stack) || e) }, 1);
});
