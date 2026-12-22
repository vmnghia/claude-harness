#!/usr/bin/env node
// review-paths.cjs <pathspec | generated | test-regex>
// The paths project.md takes out of a review (generated_paths) and the ones it calls tests
// (test_paths), for scripts/review-tree.sh and scripts/tree-delta.sh.
//   pathspec    NUL-separated git pathspecs: `:!.claude`, then `:(exclude,glob)<p>` per generated path
//   generated   the project's only: nothing without the key
//   test-regex  one ERE that matches a path test_paths covers: nothing without the key
// It reads the project.md of the .claude/ it is installed in, not the tree under review, which may be
// a worktree without .claude/. A missing file, block or key is the default. Exit 2 with a message, and
// nothing on stdout, for a block that does not parse, a value that is not a list of strings, or a path
// refused below: "no excludes" must never stand in for a list nobody could read.
//
// require()d, it gives harnessKey, the strict reader. project-config.cjs prints nothing for a bad block,
// as a hook must never crash; a script whose answer depends on the key uses this one instead.
const fs = require("fs"), path = require("path");
const PROJECT_MD = path.join(__dirname, "..", "..", "project.md");

// harnessKey(key, file = PROJECT_MD): the value at a key ("a" or "a.b") of the ```json harness block.
// undefined when the file, the block or the key is missing, or the value is null. Throws an Error whose
// message names the file when it cannot be read, or its block is not closed, does not parse or is no object.
function harnessKey(key, file = PROJECT_MD) {
  let md;
  try { md = fs.readFileSync(file, "utf8"); } catch (e) {
    if (e.code === "ENOENT") return undefined;
    throw new Error(`${file}: ${e.message}`);
  }
  const m = md.match(/```json harness\s*\n([\s\S]*?)\n```/);   // the block project-config.cjs reads
  if (!m) {
    if (/^```json harness\s*$/m.test(md)) throw new Error(`${file}: the json harness block is empty or never closed`);
    return undefined;
  }
  let v;
  try { v = JSON.parse(m[1]); } catch (e) { throw new Error(`${file}: the json harness block does not parse: ${e.message}`); }
  if (v === null || typeof v !== "object" || Array.isArray(v)) throw new Error(`${file}: the json harness block is not an object`);
  for (const k of key.split(".")) v = v == null ? undefined : v[k];
  return v == null ? undefined : v;
}

// globs(key): a list of git glob paths from the repository root, each with at least one literal folder or
// file name, so no entry can cover the whole tree. A backslash counts as a wildcard: git reads it as an escape.
const segments = (p) => p.split("/").filter((s) => s && s !== ".");
function globs(key) {
  const list = harnessKey(key);
  if (list === undefined) return [];
  const bad = (why) => { throw new Error(`${PROJECT_MD}: ${key}: ${why}`); };
  if (!Array.isArray(list) || list.some((p) => typeof p !== "string")) bad("must be a list of strings");
  for (const p of list) {
    const q = JSON.stringify(p);
    if (/[\x00-\x1f]/.test(p)) bad(`${q} holds a control character`);
    if (p.startsWith("/")) bad(`${q} is absolute: write it from the repository root`);
    if (/^[:!]/.test(p)) bad(`${q} starts with "${p[0]}": write a plain path`);
    if (segments(p).includes("..")) bad(`${q} holds ".."`);
    if (!segments(p).some((s) => !/[*?[\\]/.test(s))) bad(`${q} names no folder or file: it could cover the whole tree`);
  }
  return list;
}

// ere(glob): what git's `:(glob)` matches, as an ERE without its anchors: `*` and `?` stay inside one
// folder, and so does a negated class, `**` as a whole segment crosses folders, a path without wildcards
// covers what is under it. git matches bytes: match with LC_ALL=C.
function ere(glob) {
  const seg = (s) => s.replace(/\[([!^]?)(\]?(?:\[:\w+:\]|\\.|[^\]\\])*)\]|\\(.)|\*+|[^]/g, (t, not, set, esc) =>
    set ? (not ? `[^${set.replace(/\\(.)/g, "$1").replace(/-?$/, "/$&")}]` : `[${set.replace(/\\(.)/g, "$1")}]`)
      : t[0] === "*" ? "[^/]*" : t === "?" ? "[^/]" : (esc || t).replace(/[.+*?^$(){}|[\\]/g, "\\$&"));
  const segs = segments(glob), last = segs.length - 1;
  const body = segs.map((s, i) => s !== "**" ? seg(s) + (i < last ? "/" : "") : i < last ? "(.*/)?" : ".+").join("");
  if (/[*?[\\]/.test(glob)) return body + (glob.endsWith("/") ? "/" : "");
  return body + (glob.endsWith("/") ? "/.+" : "(/.*)?");
}

module.exports = { harnessKey };

if (require.main === module) {
  const mode = process.argv[2];
  try {
    if (mode === "pathspec" || mode === "generated") {
      const out = globs("generated_paths").map((p) => `:(exclude,glob)${p}`);
      if (mode === "pathspec") out.unshift(":!.claude");
      process.stdout.write(out.map((p) => p + "\0").join(""));
    } else if (mode === "test-regex") {
      const list = globs("test_paths");
      if (list.length) process.stdout.write(`^(${list.map(ere).join("|")})$`);
    } else throw new Error("usage: review-paths.cjs <pathspec | generated | test-regex>");
  } catch (e) {
    process.stderr.write(`review-paths: ${e.message}\n`);
    process.exitCode = 2;
  }
}
