#!/usr/bin/env node
// role-context.cjs <chunk>      SubagentStart hook logic; hooks/role-context.sh runs it once per chunk (1-4)
// role-context.cjs --plan <agent>   prints "<where>\t<bytes>\t<path>" per resolved file
// role-context.cjs --room <path>    prints the most bytes that file (repo-relative) can inject: above it, it fits no chunk
// role-context.cjs --roles          prints "<agent>\t<entry>\t<entry>…" per mapped agent, in map order
// role-context.cjs --project-always prints the repo-relative files the word `project-always` resolves to
//
// Looks the dispatched agent_type up in <project>/.claude/hooks/role-context.json and emits that role's
// files as additionalContext, so a role gets the rule text it acts on without choosing to Read it.
//
// Map: { "<agent>": [<entry>, ...] }. An entry is a path relative to .claude/ with at most one `*`
// (expanded sorted), or one of two words:
//   project-always  every .claude/rules/project/*.md whose frontmatter has `load: always`, guides-index.md first
//   root-claude-md  <project>/CLAUDE.md (not .claude/CLAUDE.md, not the user's global one)
// A missing file is skipped. An entry with a `..` segment or an absolute path would leave .claude/: it is
// skipped and logged. An unmapped agent (built-in, plugin, any agent not listed) gets nothing.
//
// Packing: the role's files, in list order, whole, first-fit into chunks 1-4 of at most CHUNK_MAX UTF-8
// bytes: the header line, then per file a line `=== <path> ===`, its text (a leading frontmatter block
// stripped only when it closes) and a blank line. A file that fits no chunk is never cut: chunk 1 ends
// with `Read <path> before you start.` for it (chunk 1 keeps room for those lines), or, for a role whose
// agent file lists tools without Read, one `Role context missing: …` line its report must carry.
// Chunks arrive in no fixed order, so each stands alone.
//
// @imports: an injected file's `@<path>` tokens (Claude Code's import syntax: `@` and a relative or `~/`
// path, at a line start or after whitespace, outside code fences and backticks) are not inlined. A token
// whose target exists as a file, relative to the importing file's directory or to ~, gets the same
// fallback line in chunk 1, unless that target is injected itself. Any other token (@username, an email,
// a missing file) is ignored.
//
// --plan: <where> is a chunk number, `read` (fits no chunk) or `missing`; <bytes> is what the file
// injects (frontmatter stripped; 0 when missing). install.sh and harness-check use it: nothing else
// computes packing.
//
// --room: CHUNK_MAX minus the header line and that file's own overhead (its separator line and the one or
// two newlines after its text, by whether the text ends with one; an absent file counts as ending with one).
// install.sh warns about a `read` file over its room: a crowded-out file is within it.
//
// --roles and --project-always: install.sh runs --plan for each role --roles lists, and asks
// --project-always whether the project has load: always rules that no helper role receives.
//
// Never fails a dispatch: every path exits 0. Stdin that is not a SubagentStart JSON with agent_type →
// nothing. An unreadable map → nothing, one line in .claude/logs/role-context.log. Any other error →
// logged, and chunk 1 names the role's entries for reading.
const fs = require("fs"), path = require("path"), os = require("os");
const CHUNK_MAX = 9000, CHUNKS = 4;
const HEADER = "These harness files are already in your context (injected at dispatch). Do not Read them again.";
const PROJECT = process.env.CLAUDE_PROJECT_DIR || process.cwd();
const DOT = path.join(PROJECT, ".claude");
const MAP = path.join(DOT, "hooks", "role-context.json");
const bytes = (s) => Buffer.byteLength(s, "utf8");

function log(agent, msg) {
  try {
    fs.mkdirSync(path.join(DOT, "logs"), { recursive: true });
    const line = new Date().toISOString() + " " + (agent || "-") + ": " + String(msg).replace(/\s+/g, " ") + "\n";
    fs.appendFileSync(path.join(DOT, "logs", "role-context.log"), line);
  } catch (e) { /* logging must not fail the hook */ }
}

// [frontmatter, body]: frontmatter is null unless the text opens with a `---` line and a later line is
// `---` (CRLF allowed). An unclosed block is not frontmatter: the whole text is the body.
function splitFrontmatter(text) {
  const open = text.match(/^---\r?\n/);
  if (!open) return [null, text];
  let i = open[0].length;
  while (i <= text.length) {
    const nl = text.indexOf("\n", i), end = nl === -1 ? text.length : nl;
    if (text.slice(i, end).replace(/\r$/, "") === "---") return [text.slice(open[0].length, i), nl === -1 ? "" : text.slice(nl + 1)];
    if (nl === -1) break;
    i = nl + 1;
  }
  return [null, text];
}
const fmLines = (fm) => (fm === null ? [] : fm.split(/\r?\n/));

function projectAlways() {
  const dir = path.join(DOT, "rules", "project");
  let names;
  try { names = fs.readdirSync(dir).filter((n) => n.endsWith(".md")).sort(); } catch (e) { return []; }
  const picked = names.filter((n) => {
    try { return fmLines(splitFrontmatter(fs.readFileSync(path.join(dir, n), "utf8"))[0]).some((l) => /^load:\s*always\s*$/.test(l)); }
    catch (e) { return false; }
  });
  return picked.includes("guides-index.md") ? ["guides-index.md", ...picked.filter((n) => n !== "guides-index.md")] : picked;
}

function expand(pattern) { // a path under .claude/ with one `*` → the existing files it matches, sorted
  const segs = pattern.split("/"), i = segs.findIndex((s) => s.includes("*"));
  const parts = segs[i].split("*");
  if (parts.length !== 2) throw new Error("more than one * in map entry " + pattern);
  const [pre, post] = parts, base = segs.slice(0, i).join("/"), rest = segs.slice(i + 1).join("/");
  let names;
  try { names = fs.readdirSync(path.join(DOT, base)); } catch (e) { return []; }
  return names
    .filter((n) => !n.startsWith(".") && n.length >= pre.length + post.length && n.startsWith(pre) && n.endsWith(post))
    .map((n) => [base, n, rest].filter(Boolean).join("/"))
    .filter((r) => { try { return fs.statSync(path.join(DOT, r)).isFile(); } catch (e) { return false; } })
    .sort();
}

const escapes = (e) => path.isAbsolute(e) || e.split(/[\\/]/).includes(".."); // the entry would leave .claude/

function resolve(entries) { // → { files: [{ rel, abs }], rejected }: rel is relative to the repo root; first occurrence wins
  const out = [], seen = new Set(), rejected = [];
  const add = (rel, abs) => { if (!seen.has(abs)) { seen.add(abs); out.push({ rel, abs }); } };
  for (const e of entries) {
    if (e === "root-claude-md") add("CLAUDE.md", path.join(PROJECT, "CLAUDE.md"));
    else if (escapes(e)) rejected.push(e);
    else if (e === "project-always") for (const n of projectAlways()) add(".claude/rules/project/" + n, path.join(DOT, "rules", "project", n));
    else if (e.includes("*")) for (const r of expand(e)) add(".claude/" + r, path.join(DOT, r));
    else add(".claude/" + e, path.join(DOT, e));
  }
  return { files: out, rejected };
}

// The existing files a body imports with `@<path>`, as [{ rel, abs }]; rel is repo-relative, `~/…` for a
// `~/` token, else absolute. Fenced blocks and backtick spans are skipped; trailing punctuation is not the path's.
function imports(body, abs) {
  const out = [];
  let fence = false;
  for (const line of body.split(/\r?\n/)) {
    if (/^\s*(```|~~~)/.test(line)) { fence = !fence; continue; }
    if (fence) continue;
    for (const m of line.replace(/(`+).*?\1/g, " ").matchAll(/(?:^|\s)@(\S+)/g)) {
      const tok = m[1].replace(/[.,;:!?)\]'"]+$/, "");
      if (!tok || tok.startsWith("/")) continue;
      const home = tok.startsWith("~/"), target = home ? path.join(os.homedir(), tok.slice(2)) : path.resolve(path.dirname(abs), tok);
      try { if (!fs.statSync(target).isFile()) continue; } catch (e) { continue; }
      const inRepo = path.relative(PROJECT, target);
      out.push({ abs: target, rel: home ? "~/" + path.relative(os.homedir(), target) : inRepo.startsWith("..") || path.isAbsolute(inRepo) ? target : inRepo });
    }
  }
  return out;
}

// A role is "without Read" when .claude/agents/<agent>.md exists and its tools: line has no Read token.
// No file (a user-level or plugin agent) or no tools: line (all tools) → it has Read.
function withoutRead(agent) {
  if (!/^[A-Za-z0-9._-]+$/.test(agent)) return false;
  let text;
  try { text = fs.readFileSync(path.join(DOT, "agents", agent + ".md"), "utf8"); } catch (e) { return false; }
  const line = fmLines(splitFrontmatter(text)[0]).find((l) => /^tools:/.test(l));
  return line !== undefined && !line.slice(6).split(/[\s,[\]"']+/).includes("Read");
}

function fallback(paths, noRead) { // the lines naming files that are not in context
  if (!paths.length) return "";
  if (noRead) return "Role context missing: " + paths.join(", ") + '. Put "role_context: missing" in your report.';
  return paths.map((p) => "Read " + p + " before you start.").join("\n");
}

const piece = (rel, body) => "=== " + rel + " ===\n" + body + (body.endsWith("\n") ? "\n" : "\n\n");

function room(rel) {
  let body = "\n";
  try { body = splitFrontmatter(fs.readFileSync(path.join(PROJECT, rel), "utf8"))[1]; } catch (e) { /* absent: ends with a newline */ }
  return CHUNK_MAX - bytes(HEADER + "\n") - (bytes(piece(rel, body)) - bytes(body));
}

function plan(entries, noRead) {
  const { files: resolved, rejected } = resolve(entries);
  const files = resolved.map((f) => {
    let text;
    try { text = fs.readFileSync(f.abs, "utf8"); }
    catch (e) { if (["ENOENT", "ENOTDIR", "EISDIR"].includes(e.code)) return { ...f, where: "missing", size: 0 }; throw e; }
    const body = splitFrontmatter(text)[1], p = piece(f.rel, body);
    return { ...f, body, size: bytes(body), piece: p, cost: bytes(p) };
  });
  const present = files.filter((f) => f.where !== "missing"), head = bytes(HEADER + "\n");
  // Chunk 1 ends with the fallback lines, which depend on what is left out: re-pack with chunk 1 that
  // much smaller until they fit. The reserve only grows and is bounded, so this ends.
  for (let reserve = 0; ;) {
    const used = Array(CHUNKS).fill(head), chunks = Array.from({ length: CHUNKS }, () => []), left = [];
    for (const f of present) {
      const k = used.findIndex((u, j) => u + f.cost <= CHUNK_MAX - (j === 0 ? reserve : 0));
      if (k === -1) { f.where = "read"; left.push(f); } else { f.where = k + 1; used[k] += f.cost; chunks[k].push(f); }
    }
    // what is named for reading: the files left out, then the existing @import targets of the injected ones
    const injected = new Set(present.filter((f) => f.where !== "read").map((f) => f.abs)), named = new Set(), rels = [];
    for (const f of [...left, ...present.filter((g) => injected.has(g.abs)).flatMap((g) => imports(g.body, g.abs))])
      if (!injected.has(f.abs) && !named.has(f.abs)) { named.add(f.abs); rels.push(f.rel); }
    const tail = fallback(rels, noRead), need = bytes(tail);
    if (used[0] + need <= CHUNK_MAX || need <= reserve) return { files, chunks, tail, rejected };
    reserve = need;
  }
}

function chunkText(p, n) {
  const files = p.chunks[n - 1], tail = n === 1 ? p.tail : "";
  return (files.length ? HEADER + "\n" + files.map((f) => f.piece).join("") : "") + tail;
}

function emit(text) {
  if (text) process.stdout.write(JSON.stringify({ hookSpecificOutput: { hookEventName: "SubagentStart", additionalContext: text } }));
}

function entryPath(e) { // how an entry is named when the hook could not resolve it
  if (e === "root-claude-md") return "CLAUDE.md";
  if (e === "project-always") return ".claude/rules/project/*.md (those with load: always)";
  return ".claude/" + e;
}

function loadMap() {
  const m = JSON.parse(fs.readFileSync(MAP, "utf8"));
  if (!m || typeof m !== "object" || Array.isArray(m)) throw new Error("not a JSON object");
  return m;
}
function roleEntries(map, agent) { // undefined when unmapped; throws on a malformed entry
  if (!Object.prototype.hasOwnProperty.call(map, agent)) return undefined;
  const e = map[agent];
  if (!Array.isArray(e) || !e.every((x) => typeof x === "string")) throw new Error("map entry for " + agent + " is not a list of strings");
  return e;
}

function hook(chunk, input) {
  let agent;
  try { const j = JSON.parse(input); agent = j && typeof j.agent_type === "string" ? j.agent_type : ""; } catch (e) { return; }
  if (!agent || !(chunk >= 1 && chunk <= CHUNKS)) return;
  let map;
  try { map = loadMap(); } catch (e) { if (chunk === 1) log(agent, "map unreadable (" + MAP + "): " + e.message); return; }
  const raw = Object.prototype.hasOwnProperty.call(map, agent) ? map[agent] : undefined;
  if (raw === undefined) return;
  let noRead = false;
  try {
    noRead = withoutRead(agent);
    const p = plan(roleEntries(map, agent), noRead);
    if (chunk === 1 && p.rejected.length) log(agent, "map entries outside .claude/ skipped: " + p.rejected.join(", "));
    emit(chunkText(p, chunk));
  } catch (e) {
    if (chunk !== 1) return;
    log(agent, e.message);
    emit(fallback((Array.isArray(raw) ? raw : []).filter((x) => typeof x === "string" && (x === "root-claude-md" || !escapes(x))).map(entryPath), noRead));
  }
}

const [arg, agentArg] = process.argv.slice(2);
if (arg === "--plan") {
  try {
    const entries = roleEntries(loadMap(), agentArg || "");
    if (entries) for (const f of plan(entries, withoutRead(agentArg)).files) process.stdout.write(f.where + "\t" + f.size + "\t" + f.rel + "\n");
  } catch (e) { process.stderr.write("role-context --plan: " + e.message + "\n"); }
} else if (arg === "--room") {
  if (agentArg) process.stdout.write(room(agentArg) + "\n");
} else if (arg === "--roles") {
  try {
    const map = loadMap();
    for (const agent of Object.keys(map)) {
      try { process.stdout.write([agent, ...roleEntries(map, agent)].join("\t") + "\n"); }
      catch (e) { process.stderr.write("role-context --roles: " + e.message + "\n"); }
    }
  } catch (e) { process.stderr.write("role-context --roles: " + e.message + "\n"); }
} else if (arg === "--project-always") {
  for (const n of projectAlways()) process.stdout.write(".claude/rules/project/" + n + "\n");
} else {
  // Bounded read: an open, silent stdin must never hang a dispatch.
  let input = "", done = false;
  const finish = () => {
    if (done) return;
    done = true; clearTimeout(timer); process.stdin.destroy();
    try { hook(Number(arg), input); } catch (e) { /* never fail a dispatch */ }
  };
  const timer = setTimeout(finish, 2000);
  process.stdin.setEncoding("utf8");
  process.stdin.on("data", (d) => { input += d; }).on("end", finish).on("error", finish);
}
process.exitCode = 0;
