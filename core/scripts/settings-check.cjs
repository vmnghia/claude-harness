#!/usr/bin/env node
// settings-check.cjs: reads the settings a project wrote (project.md's ```json harness block, and the `Red run`
// column of its testing-guide index) and says what is wrong with them, before a review or a bug run meets it.
// A mistyped key is otherwise silent: every reader falls back to its default.
//   "  FAIL  settings: …"  a value nothing can use, or a key one slip away from a real one
//   "  WARN  settings: …"  legal, and probably not what was meant
// Nothing printed: nothing to say. Exit 1 with at least one FAIL, else 0. It writes nothing.
//
// It checks the project.md of the .claude/ it is installed in. generated_paths, test_paths, known_failures and
// prover.siblings are judged by the scripts that use them (review-paths.cjs, test-verdict.cjs --check, prover.cjs
// layout), so there is one set of rules. harness-check.sh § 3 runs it; install.sh prints it on install, --update
// and --doctor. `packs` names are install.sh's to refuse.
"use strict";
const fs = require("fs"), path = require("path"), cp = require("child_process");
const DOT = path.join(__dirname, ".."), ROOT = path.join(DOT, ".."), MD = path.join(DOT, "project.md");
let fails = 0;
const line = (level, s) => console.log(`  ${level}  settings: ${String(s).replace(/\s+/g, " ")}`); // one line each: callers count and filter them
const fail = (s) => { fails++; line("FAIL", s); }, warn = (s) => line("WARN", s);
const read = (f) => { try { return fs.readFileSync(f, "utf8"); } catch (e) { return ""; } }; // a text to search; a missing one holds nothing

const isStr = (v) => typeof v === "string", isObj = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
const int = (min) => [(v) => Number.isInteger(v) && v >= min, `a whole number, ${min} or above`];
const STRINGS = [(v) => Array.isArray(v) && v.every((s) => isStr(s) && s), "a list of strings"];
const TEXT = [isStr, "a string"];
const ANY = [() => true]; // judged by its own script below
// every setting: a rule [test, what it must be], or an object of rules
const RULES = {
  shared_branches: STRINGS, test_runner_marker: TEXT, measurement_lock: TEXT, heavy_commands: STRINGS,
  dev_ports: [(v) => Array.isArray(v) && v.every((p) => Number.isInteger(p) && p > 0 && p < 65536), "a list of port numbers"],
  lint_on_request_only: [(v) => typeof v === "boolean", "true or false"],
  thoroughness: { preset: [(v) => ["quick", "standard", "thorough", "exhaustive"].includes(v), "quick, standard, thorough or exhaustive"],
    width: [(v) => isObj(v) && Object.values(v).every((n) => Number.isInteger(n) && n > 0), "an object of agent names and whole numbers above 0"], dry_rounds: int(0), max_agents: int(1) },
  prover: { setup: TEXT, test_one: TEXT, siblings: ANY },
  readiness: { max_iter: int(0), max_mutants: int(0), per_hunk: int(0), max_assertions: int(0) },
  related_repos: [(v) => Array.isArray(v) && v.every(isObj), "a list of {name, path, branch}"],
  generated_paths: ANY, test_paths: ANY,
  known_failures: { file: ANY, failed: ANY, summary: ANY, total: ANY, min_total: ANY, broken: ANY },
  packs: STRINGS,
};

function distance(a, b) { // edits between two words
  let row = [...b].map((_, i) => i + 1);
  [...a].forEach((x, i) => { let diag = i, left = i + 1; row = row.map((up, j) => { const d = Math.min(up + 1, left + 1, diag + (x === b[j] ? 0 : 1)); diag = up; left = d; return d; }); });
  return b.length ? row[b.length - 1] : a.length;
}
const bare = (k) => k.toLowerCase().replace(/[^a-z]/g, "");
const slip = (k, real) => distance(bare(k), bare(real)) <= (bare(real).length <= 8 ? 1 : 2); // "paths" is not a slip of "packs", nor "exports" of "dev_ports"
function check(value, rules, at) { // the keys and values of one object
  for (const [k, v] of Object.entries(value)) {
    const name = at + k, rule = Object.prototype.hasOwnProperty.call(rules, k) ? rules[k] : null;
    if (!rule) {
      if (/^[_/#]/.test(k)) continue; // commented out
      const near = Object.keys(rules).filter((r) => slip(k, r)).sort((x, y) => distance(bare(k), bare(x)) - distance(bare(k), bare(y)))[0];
      if (near) fail(`"${name}" is not a setting: did you mean "${at}${near}"?`); else warn(`"${name}" is not a setting the harness reads`);
    } else if (v === null) continue;
    else if (Array.isArray(rule)) { if (!rule[0](v)) fail(`${name} must be ${rule[1]}`); }
    else if (!isObj(v)) fail(`${name} must be an object`);
    else check(v, rule, name + ".");
  }
}
// ask(script, args): a script's own judgement of a key. Its message without the program name and the path every line would repeat
function ask(script, args) {
  const r = cp.spawnSync(process.execPath, [path.join(DOT, script), ...args], { cwd: ROOT, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
  if (r.status === 0) return true;
  let msg = (r.stderr || "").trim() || (r.stdout || "").trim();
  try { msg = JSON.parse(r.stdout).error || msg; } catch (e) { /* not the prover's JSON */ }
  const lines = msg.split("\n"); // node's own report of an error ends with its version: the message is the `Error:` line
  msg = (lines.find((l) => /^\w*Error: /.test(l)) || lines.pop()).replace(/^verdict: FAIL \((.*)\)$/, "$1").replace(/^(review-paths|refused): /, "");
  fail(msg.replace(/^.*?project\.md: /, "")); // the root may hold spaces
  return false;
}
function widths(w) { // the agents that take a width are guides/thoroughness.md § Knob table's rows without a reason
  const rows = [...read(path.join(DOT, "guides", "thoroughness.md")).matchAll(/^\| `([a-z-]+)`.*\| — \|$/gm)].map((r) => r[1]);
  for (const [k, n] of rows.length ? Object.entries(w) : []) {
    const floor = ["adversarial-reviewer", "research-critic"].includes(k) ? 2 : 1;
    if (!rows.includes(k)) fail(`thoroughness.width: "${k}" takes no width, so it is ignored: write ${rows.join(", ")}`);
    else if (n > 8) warn(`thoroughness.width.${k} is ${n}: 8 is used`);
    else if (n < floor) warn(`thoroughness.width.${k} is ${n}, below its floor of ${floor}: it is ignored`);
  }
}
function files(dir) { // every file under it; a link to a file is followed, a dangling one skipped
  let names; try { names = fs.readdirSync(dir); } catch (e) { return []; }
  return names.flatMap((n) => { const f = path.join(dir, n); try { return fs.lstatSync(f).isDirectory() ? files(f) : fs.statSync(f).isFile() ? [f] : []; } catch (e) { return []; } });
}
const git = (...a) => cp.spawnSync("git", ["--no-optional-locks", ...a], { cwd: ROOT, encoding: "utf8" });

function settings() {
  const { harnessKey } = require("../hooks/lib/review-paths.cjs");
  const all = {};
  try { harnessKey("packs"); } catch (e) { fail(e.message.replace(/^.*?project\.md: /, "")); return; } // one bad block, one line
  if (!fs.existsSync(MD)) return;
  const md = fs.readFileSync(MD, "utf8"), m = md.match(/```json harness\s*\n([\s\S]*?)\n```/); // parses: harnessKey read it
  if (m) Object.assign(all, JSON.parse(m[1]));
  check(all, RULES, "");

  if (Array.isArray(all.heavy_commands)) for (const r of all.heavy_commands.filter(isStr)) {
    try { new RegExp(r); } catch (e) { fail(`heavy_commands: ${e.message}`); }
  }
  if (isObj(all.thoroughness) && RULES.thoroughness.width[0](all.thoroughness.width)) widths(all.thoroughness.width);
  if (Array.isArray(all.related_repos)) all.related_repos.filter(isObj).forEach((r, i) => {
    for (const f of ["name", "path", "branch"]) if (!isStr(r[f]) || !r[f]) fail(`related_repos[${i}].${f} is missing or not a string`);
    if (isStr(r.path) && r.path && !fs.existsSync(path.resolve(ROOT, r.path))) warn(`related_repos[${i}]: ${r.path} does not exist here: claims about it stay unverified`);
  });
  for (const [key, mode] of [["generated_paths", "pathspec"], ["test_paths", "test-regex"]]) {
    if (all[key] == null || !ask("hooks/lib/review-paths.cjs", [mode])) continue;
    for (const p of all[key]) { // a tracked or an untracked file: a generated one may be ignored, and then needs no entry. From the repo's top, as review-tree.sh
      const r = git("ls-files", "--cached", "--others", "--exclude-standard", "--", ":(top,glob)" + p);
      if (r.status === 0 && !r.stdout) warn(`${key}: ${p} matches no file here`);
    }
  }
  if (isObj(all.known_failures) && ask("scripts/test-verdict.cjs", ["--check"])) {
    // the Tests command may be a project script that calls it. Table rows only: the template's own text names the script
    const texts = [...md.split("\n").filter((l) => /^\s*\|/.test(l)), ...files(path.join(DOT, "project")).map(read)];
    if (!texts.some((t) => t.includes("test-verdict.cjs"))) warn("known_failures is set, but neither a command in project.md nor a script in .claude/project/ names scripts/test-verdict.cjs: is the Tests command wrapped in it?");
  }
  if (isObj(all.prover)) {
    if (!all.prover.setup) warn("prover.setup is missing: the test prover is skipped (write \"true\" when there is nothing to set up)");
    if (all.prover.siblings != null) ask("scripts/prover.cjs", ["layout", "--tree", ROOT]);
  }
}

function indexes() { // the `Red run` cell of each testing guide, in the project's index and every pack's
  let packs = []; try { packs = fs.readdirSync(path.join(DOT, "rules", "packs")); } catch (e) { /* none installed */ }
  for (const f of [path.join("rules", "project", "guides-index.md"), ...packs.map((p) => path.join("rules", "packs", p, "index.md"))]) {
    const lines = read(path.join(DOT, f)).split("\n");
    let head = null;
    for (const l of lines) {
      if (!/^\s*\|/.test(l)) { head = null; continue; }
      const cells = l.trim().replace(/^\||\|$/g, "").split(/(?<!\\)\|/).map((c) => c.trim());
      if (!head) {
        head = cells.map((c) => {
          const real = ["Red run", "Surface"].find((h) => slip(c, h));
          if (real && c !== real) warn(`${f}: the column "${c}" is read as "${real}": write it so`);
          return real || c;
        });
        continue;
      }
      const at = head.indexOf("Red run"), v = (cells[at] || "").replace(/`/g, "");
      if (at < 0 || !v || /^:?-+:?$/.test(v)) continue;
      if (!["drive", "test"].includes(v)) fail(`${f}: \`Red run\` is "${v}" for ${cells[0]}: it must be drive, test or empty`);
      else if (!(cells[head.indexOf("Surface")] || "")) fail(`${f}: ${cells[0]} has a \`Red run\` but no \`Surface\`: no scenario finds it`);
    }
  }
}

// whatever goes wrong here is said the same way: a stack trace would read as a broken harness
for (const part of [settings, indexes]) try { part(); } catch (e) { fail(`the check itself failed: ${(e && e.message) || e}`); }
process.exitCode = fails ? 1 : 0;
