#!/usr/bin/env node
// test-verdict.cjs [--partial] [--log <file>] --cmd '<the real test command>'
// Judges a test suite that fails before any change. It goes into project.md's Tests command, so the exit
// code of that command stays the one verdict every agent and the prover already read.
//
// It runs `bash -c <command>` in the current folder, stdin closed, and prints the last 20 lines of its output,
// then the verdict, last, for a caller that keeps only a tail:
//   known failures: <n>             failed names the names file records, one per line below
//   new failures: <n>               failed names it does not
//   RECORDED BUT NOT FAILING: <n>   only when above 0, and only when the whole suite ran
//   verdict: PASS | verdict: FAIL (<reasons>)
// Exit 0 pass; 1 a new failure, whatever else is wrong; 2 no verdict on the tests: the run is broken or
// incomplete, the key cannot be used, or wrong usage. The command does not run when the key cannot be used.
//
// The key is `known_failures` {file, failed, summary, total, min_total, broken}, all required, in the
// project.md of the .claude/ this script is in, and `file` is relative to the folder that holds that .claude/:
// the current folder may be a worktree without one. The regexes see one line at a time, without colour codes
// and trailing CR. A run with a failure passes only when the runner's own counts say the whole suite ran and
// every failure was matched by name: one test project can print its known failures while another does not compile.
// A non-zero exit without a failed name never passes, as no recorded failure explains it. Nor does an exit 0
// whose summary counts failures that `failed` did not match.
//   --partial    a filtered run: neither min_total nor the recorded names that did not fail are judged
//   --log <file> the command's whole output, as it came; relative to the current folder
"use strict";
const fs = require("fs"), path = require("path"), os = require("os"), cp = require("child_process");
const { StringDecoder } = require("string_decoder");
const DOT = path.join(__dirname, ".."), ROOT = path.join(DOT, ".."), KEY = "known_failures";
const TAIL_LINES = 20, TAIL_CHARS = 2000; // characters of one printed line
const USAGE = "usage: test-verdict.cjs [--partial] [--log <file>] --cmd '<command>'";

function verdict(code, reasons) { // the last line; exitCode, not exit(): what is printed must reach a pipe
  console.log(code ? `verdict: FAIL (${reasons.join("; ")})` : "verdict: PASS");
  process.exitCode = code;
}
const clip = (s, n) => (s.length > n ? s.slice(0, n) + "…" : s);
process.stdout.on("error", () => {}); // the reader is gone (`| head`): the exit code still counts

function args(argv) {
  const a = { partial: false };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--partial") a.partial = true;
    else if ((argv[i] === "--log" || argv[i] === "--cmd") && argv[i + 1]) { a[argv[i].slice(2)] = argv[i + 1]; i++; }
    else throw new Error(`${argv[i]}: unknown, or without its value. ${USAGE}`);
  }
  if (!a.cmd) throw new Error(USAGE);
  return a;
}

function config() { // {recorded, failed, summary, total, broken, min_total}; throws naming what is missing or wrong
  const { harnessKey } = require("../hooks/lib/review-paths.cjs"); // here, so that a missing file is exit 2, not node's 1
  const md = path.join(DOT, "project.md"), k = harnessKey(KEY);
  if (k === undefined) throw new Error(`${md}: no ${KEY} key`);
  if (typeof k !== "object" || Array.isArray(k)) throw new Error(`${md}: ${KEY} must be an object`);
  const bad = (f, why) => { throw new Error(`${md}: ${KEY}.${f} ${why}`); };
  const c = {};
  for (const f of ["file", "failed", "summary", "total", "broken"]) if (typeof k[f] !== "string" || !k[f]) bad(f, "is missing or not a string");
  if (!Number.isInteger(k.min_total) || k.min_total < 1) bad("min_total", "is missing or not a whole number above 0");
  for (const f of ["failed", "summary", "total", "broken"]) {
    try { c[f] = new RegExp(k[f]); } catch (e) { bad(f, "is not a valid regex: " + e.message); }
    if (f !== "broken" && new RegExp(k[f] + "|").exec("").length < 2) bad(f, "has no group 1");
  }
  let names;
  try { names = fs.readFileSync(path.resolve(ROOT, k.file), "utf8"); } catch (e) { bad("file", "cannot be read: " + e.message); }
  // a comment is a whole line: a test's name may hold a `#`
  c.recorded = new Set(names.replace(/^\uFEFF/, "").split("\n").map((l) => l.trim()).filter((l) => l && !l.startsWith("#")));
  c.min_total = k.min_total;
  return c;
}

const plain = (l) => l.replace(/\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\))/g, "").replace(/\r+$/, "");

// run(cmd, logFd, onLine): every line goes to onLine as it comes, so no output is too large to match.
// → {code, signal, error?, logError?}
function run(cmd, logFd, onLine) {
  return new Promise((resolve) => {
    // one pipe for both streams keeps the lines whole and in order. Not detached: the prover kills the process group
    const child = cp.spawn("bash", ["-c", 'exec bash -c "$1" 2>&1', "bash", cmd], { stdio: ["ignore", "pipe", "inherit"] });
    const dec = new StringDecoder("utf8");
    let parts = [], got = 0, r = null, logError = null, ended = false, timer = null;
    const feed = (s) => {
      if (!s.includes("\n")) { if (s) parts.push(s); return; } // joined once, at its newline
      const lines = (parts.join("") + s).split("\n");
      parts = [lines.pop()];
      for (const l of lines) onLine(plain(l));
    };
    child.stdout.on("data", (d) => {
      got++;
      if (logFd !== null && !logError) try { for (let n = 0; n < d.length;) n += fs.writeSync(logFd, d, n); } catch (e) { logError = e.message; }
      feed(dec.write(d));
    });
    const finish = () => {
      if (ended) return;
      ended = true;
      clearInterval(timer);
      child.stdout.destroy();
      feed(dec.end());
      const last = plain(parts.join(""));
      if (last) onLine(last);
      resolve({ ...r, logError });
    };
    child.on("error", (e) => { r = { error: e.message }; finish(); });
    child.on("close", (code, signal) => { r = { code, signal }; finish(); });
    // a build server or a job the command left behind can hold the pipe open for ever: after the exit, stop
    // when it has been quiet for a second, or after 10 seconds
    child.on("exit", (code, signal) => {
      if (ended) return;
      r = { code, signal };
      let seen = got, quiet = 0, ticks = 0;
      timer = setInterval(() => {
        quiet = got === seen ? quiet + 1 : 0; seen = got;
        if (quiet >= 4 || ++ticks >= 40) finish();
      }, 250);
    });
  });
}

// the signal that ended the command: its own, or the 128+n a shell reports for a program it ran
function signalOf(r) {
  if (r.signal) return r.signal;
  const s = Object.entries(os.constants.signals).find(([, n]) => r.code === 128 + n);
  return s ? s[0] : null;
}

async function main() {
  const a = args(process.argv.slice(2)), c = config();
  const logFd = a.log ? fs.openSync(a.log, "w") : null;
  const known = new Set(), fresh = new Set(), tail = [], why = [];
  const count = { summary: { lines: 0, sum: 0 }, total: { lines: 0, sum: 0 } };
  let failedLines = 0, brokenLine = null;
  const unread = {}; // per regex, the first line it matched without a usable group 1
  const r = await run(a.cmd, logFd, (line) => {
    tail.push(line); if (tail.length > TAIL_LINES) tail.shift();
    let m = c.failed.exec(line);
    if (m) {
      const name = (m[1] || "").trim();
      failedLines++;
      if (name) (c.recorded.has(name) ? known : fresh).add(name);
      else unread.failed = unread.failed || `\`failed\` matched a line without a name: ${clip(line, 200)}`;
    }
    for (const f of ["summary", "total"]) {
      if (!(m = c[f].exec(line))) continue;
      count[f].lines++;
      if (/^\d+$/.test(m[1] || "")) count[f].sum += Number(m[1]);
      else unread[f] = unread[f] || `\`${f}\` matched a line without a plain number in group 1: ${clip(line, 200)}`;
    }
    if (brokenLine === null && c.broken.test(line)) brokenLine = line;
  });
  if (logFd !== null) fs.closeSync(logFd);

  // why the run is no evidence about the whole suite. The summary must agree with the matched names whatever the
  // exit code. The rest is not asked of a clean exit without a failed name; it is of an exit 0 with one
  // (`… | tee`, `|| true`): there the exit code says nothing
  const signal = signalOf(r);
  if (r.error) why.push("the command could not start: " + r.error);
  else if (signal) why.push(`the command was killed by ${signal}`);
  else if (r.code !== 0 && !failedLines) why.push(`the command exited ${r.code} without a failed test: no recorded failure explains it`);
  if (unread.summary) why.push(unread.summary);
  else if (count.summary.lines && count.summary.sum !== failedLines) why.push(`the runner counts ${count.summary.sum} failed, \`failed\` matched ${failedLines}`);
  if (!r.error && (r.code !== 0 || failedLines)) {
    if (brokenLine !== null) why.push("part of the run never happened: " + clip(brokenLine.trim(), 200));
    for (const f of ["failed", "total"]) if (unread[f]) why.push(unread[f]);
    if (!count.summary.lines) why.push("no line matches `summary`: the runner did not report its failures");
    if (!a.partial && count.total.sum < c.min_total) why.push(count.total.lines ? `${count.total.sum} tests ran, under min_total ${c.min_total}` : "no line matches `total`: the number of tests is unknown");
  }

  const list = (title, names) => console.log([`${title}: ${names.length}`, ...names.map((n) => "  " + n)].join("\n"));
  for (const l of tail) console.log(clip(l, TAIL_CHARS));
  console.log("");
  if (r.logError) console.log(`the log ${a.log} is not complete: ${r.logError}`);
  list("known failures", [...known]);
  list("new failures", [...fresh]);
  // a test that never ran has not stopped failing: say nothing about a broken run
  const gone = a.partial || why.length ? [] : [...c.recorded].filter((n) => !known.has(n));
  if (gone.length) list("RECORDED BUT NOT FAILING", gone);
  if (fresh.size) why.unshift(`${fresh.size} new failure${fresh.size > 1 ? "s" : ""}`);
  verdict(fresh.size ? 1 : why.length ? 2 : 0, why);
}
main().catch((e) => verdict(2, [String((e && e.message) || e).split("\n")[0]]));
