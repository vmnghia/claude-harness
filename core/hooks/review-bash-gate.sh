#!/usr/bin/env bash
# PreToolUse(Bash) hook — the Bash boundary for adversarial-reviewer, review-judge, research-critic,
# research-judge and fact-checker.
# Registered in settings.json for every Bash call; it reads the call's `agent_type` and allows
# everything from any other caller (the main session, Coder, the research team). A hook in an
# agent file's own frontmatter never fired for PreToolUse here (measured 2026-10-22, Claude Code
# 2.1.308, fresh `claude -p`), which is why this one is project-wide and self-scoping.
#
# Allowed, and nothing else:
#   - read-only git: status, diff, log, show, merge-base, rev-parse, branch --show-current,
#     check-ignore, ls-files (never --output); `git -C <path>` before them is fine, `-c` is not.
#     Never against a repo under /tmp/claude- (cwd, `cd` or `-C`): a hunter can write one there
#     whose .git/config runs a command on `git status`
#   - a throwaway script under the session scratchpad: `node <path>` or `python3 -I <path>`,
#     where <path> is /tmp/claude-*/…/scratchpad/… without `..`; `cd` and `mkdir -p` to such a
#     path; a relative script after a `cd` into one; `cd` to exactly the project root
#     ($CLAUDE_PROJECT_DIR, by realpath), so an agent whose cwd moved into its scratchpad can return
#   A `cd` (absolute path only: a relative one follows CDPATH) moves the later commands of the call
#   only as `cd <path> && …`, never after `|` or `||` and with only `&&` / `|` after it, since bash
#   would otherwise run them in a subshell, skip the cd, or carry on after a failed one
#   - writing such a script: a redirect, `tee` or a *quoted* heredoc whose targets are all
#     scratchpad paths
#   - read-only filters: cat, head, tail, wc, grep, rg (never --pre/--pre-glob/--hostname-bin),
#     sed (only as `sed --sandbox …`, never -i), sort (never -o/--output/--compress-program),
#     uniq (at most one file: a second one is written), cut, tr, ls,
#     find (never -delete/-exec/-execdir/-ok/-okdir/-fprint/-fprint0/-fprintf/-fls), sha256sum,
#     xargs (only -0 -r -t -x and numeric -n/-P/-L/-s, onto sha256sum/wc/grep/cat),
#     awk (options -F/-v only; no `>`, `|`, system() or `@` in the program), diff, comm, jq, stat,
#     basename, dirname, realpath, pwd, date, echo, printf, true, timeout <allowed command>
#   Option checks read the words as the program receives them (`'-i'` is `-i`), and a long option
#   is denied when it is a prefix of a denied one: GNU tools expand `sort --outp` to `--output`.
#   Shapes that rewrite words before the program sees them are denied outside quotes: `$'…'` /
#   `$"…"` (escapes: `$'\x2dexec'` is -exec), brace expansion (`{-i,x}` is two words), and a glob
#   in the arguments of sed/sort/rg/find/awk/xargs/uniq (a file named `--pre=sh` turned
#   `rg x *` into running sh on every file: measured 2026-10-26).
#   - research-critic and research-judge only, two more (everything else here binds all four types):
#     `git grep` (the read-only git rules apply; `-O`/`--open-files-in-pager` runs a program, so it
#     is denied) and `bash .claude/scripts/verify-quote.sh <url> '<quote>'`: the script path is
#     `.claude/scripts/verify-quote.sh`, optionally behind `./` or an absolute prefix, no `..`, and
#     its realpath (from the call's cwd) must equal that of $CLAUDE_PROJECT_DIR/.claude/scripts/
#     verify-quote.sh (a copy elsewhere, a symlink or a missing file is denied); then exactly two
#     words (the URL and the quote, each built from "…", '…', backslash-escaped characters and
#     unquoted characters without * ? [, so 'don'\''t' is one word)
#   Compound commands are split at separators outside quotes only (`grep 'a; b'` is one command).
#   - fact-checker: read-only git only, nothing else above (no filter, script, cd, heredoc or redirect
#     but to /dev/null or an fd). git runs only in this repo (the project root, a folder under it, or a
#     linked worktree of it, by realpath), with the git rules above plus `git grep` (never -O) and
#     `git ls-tree` (a real run asked for it, 2026-12-11), or in a `related_repos` path of
#     .claude/project.md or a folder under one (by realpath; a relative path is from the project root;
#     the root itself is never related; when the root and a related path both hold the folder, the
#     deeper wins, so a related repo under the root is still one). There only object reads pass: show,
#     log, ls-tree, rev-parse, merge-base, and `git grep <flag-only options> <pattern> origin/<branch>
#     -- [<paths>]` (exactly two operands, the second an origin/ tree-ish of plain characters, `--`
#     right after it, no backslash after `git -C <path>`; review of the branch, 2026-12-11): `status`,
#     `diff` and `ls-files` refresh that repo's .git/index, a write (review of Task 5, 2026-12-11), and grep without a
#     tree-ish reads its working tree. It never fetches: the readiness agent fetches each related repo
#     before dispatching it. Every revision named there is that fetch's ref (acceptance, 2026-12-14: the
#     checker took stale refs for current): `origin/<branch>` of a `branch` related_repos configures for
#     that path (two entries may share a path), then any `~n` / `^n`, then an optional `:<path>`; paths
#     after `--`, an option and its value in one word. Denied there: any other ref, HEAD, a range or reflog
#     entry, --all / --branches / --remotes / --tags / --glob and their kin, log -g, a show / log / ls-tree /
#     rev-parse / merge-base naming no revision (it reads HEAD), and a commit hash, but for
#     `merge-base --is-ancestor <hash> origin/<branch>` and `show <hash>` / `log -1 <hash>` (reading a
#     commit; deciding it landed is --is-ancestor's). Fix round 1 (2026-12-14): merge-base takes no option but
#     --is-ancestor and no --; the log hash form takes exactly one count and it is 1; --fork-point,
#     --ancestry-path and --merge are denied too; a hash is 7 to 40 hex digits that no branch or tag of that
#     repo is named (loose or packed); grep's tree-ish takes ~n / ^n. Its denials point at
#     agents/fact-checker.md § Boundaries.
# Denied: any other command word, any redirect (`&>`, `1&>`, `>|`, `<>` too; every unquoted `>`
# is checked) outside the scratchpad or /dev/null, `$(`, backticks, `${`, env assignments,
# unquoted heredocs and any heredoc but `<<'WORD'` / `<<"WORD"` (no `<<-`; a `<<` inside quotes is
# text, not a heredoc; the header line must end on its line and the body at a line exactly WORD),
# a lone `&` (it runs the next command unchecked), process substitution
# `<(…)` / `>(…)`, unbalanced quotes, `..` in a scratchpad path, and any segment of a compound
# command that fails the above, and an unquoted word-initial `#` (bash and the quote scan would
# disagree inside a comment). Fail closed: unreadable input is denied. Every bypass closed on
# 2026-10-26 was measured against this file first.
# Exit 0 = allow. Exit 2 = deny; stderr is shown to the agent.

INPUT=$(cat)

deny() {
  echo "review-bash-gate: DENIED — $1. Hunters, the review judge and the research critic/judge may run only read-only git and throwaway scripts under the session scratchpad; the research critic/judge may also run git grep and verify-quote.sh (policy: .claude/guides/adversarial-review.md § Tool boundaries; this is policy, not an error — do not retry the same command)" >&2
  exit 2
}

VERDICT=$(printf '%s' "$INPUT" | node -e '
  var d = "";
  process.stdin.on("data", function (c) { d += c; });
  process.stdin.on("end", function () {
    var j;
    try { j = JSON.parse(d); } catch (e) { return; }
    if (String(j.tool_name || "") !== "Bash") return process.stdout.write("allow");
    var who = String(j.agent_type || "");
    if (!GATED[who]) return process.stdout.write("allow");
    var cmd = String((j.tool_input || {}).command || "");
    if (!cmd.trim()) return process.stdout.write("empty command");
    // `cwd` follows the persisted directory of the Bash tool (measured 2026-10-26), so a `cd` from an
    // earlier call is visible here.
    var v = verdict(cmd, String(j.cwd || process.cwd()), who);
    process.stdout.write(v !== "allow" && who === "fact-checker" ? "FC:" + v : v);
  });
  var path = require("path"), fs = require("fs");

  var GATED = { "adversarial-reviewer":1, "review-judge":1, "research-critic":1, "research-judge":1, "fact-checker":1 };
  // The one script research-critic/research-judge may run, with exactly a URL and a quote after it.
  var VQ_PATH = /^(\.\/|\/[^\s]+\/)?\.claude\/scripts\/verify-quote\.sh$/;
  // One shell word in pieces, as bash reads it: "…" (no backslash), \x27…\x27, a backslash-escaped
  // character (\x27don\x27\\\x27\x27t\x27 is one word: measured 2026-11-06), or plain characters without a glob.
  var VQ_WORD = "(?:\"[^\"\\\\]*\"|\x27[^\x27]*\x27|\\\\\\S|[^\\s\"\x27\\\\*?\\[])+";
  // Where the one allowed script really is: the project root is CLAUDE_PROJECT_DIR (the hook has no git).
  function projectRoot() { return process.env.CLAUDE_PROJECT_DIR || process.cwd(); }
  // `cd <project root>` is allowed, so an agent whose cwd moved into its scratchpad can get back to
  // where the relative script and a repo it may run git in are (measured 2026-11-06).
  function isRoot(word, cwd) {
    try { return fs.realpathSync(path.resolve(cwd, word.replace(/^["\x27]|["\x27]$/g, ""))) === fs.realpathSync(projectRoot()); }
    catch (e) { return false; }
  }
  function vqPinned(word, cwd) {
    try {
      var root = projectRoot();
      return fs.realpathSync(path.resolve(cwd, word)) === fs.realpathSync(path.join(root, ".claude/scripts/verify-quote.sh"));
    } catch (e) { return false; }
  }
  var VQ_CMD = new RegExp("^bash\\s+(\\S+)\\s+" + VQ_WORD + "\\s+" + VQ_WORD + "$");
  var SCRATCH = /^\/tmp\/claude-[^\/\s]+\/[^\s]*\/scratchpad\/[^\s]*$/;
  function isScratch(p) {
    p = p.replace(/^["\x27]|["\x27]$/g, "");
    return SCRATCH.test(p) && !/(^|\/)\.\.(\/|$)/.test(p) && !/\/\.\.\//.test(p);
  }
  // `-C <path>` is the one global option allowed before the subcommand; `-c` stays out (core.pager,
  // core.fsmonitor and diff.external turn a read-only subcommand into arbitrary execution).
  var GIT_C = /^git((?:\s+-C\s+(?:"[^"]*"|\x27[^\x27]*\x27|[^\s"\x27]+))*)\s+/;
  var GIT_RO = /^(status|diff|log|show|merge-base|rev-parse|branch\s+--show-current|check-ignore|ls-files)(\s|$)/;
  var FILTERS = { cat:1, head:1, tail:1, wc:1, grep:1, rg:1, sed:1, sort:1, uniq:1, cut:1, tr:1, ls:1, find:1,
    sha256sum:1, xargs:1, awk:1, diff:1, comm:1, jq:1, stat:1, basename:1, dirname:1, realpath:1, pwd:1,
    date:1, echo:1, printf:1, "true":1 };
  var XARGS_OK = { sha256sum:1, wc:1, grep:1, cat:1 };
  var FIND_ACTIONS = { "-delete":1, "-exec":1, "-execdir":1, "-ok":1, "-okdir":1, "-fprint":1, "-fprint0":1,
    "-fprintf":1, "-fls":1 };

  // The command with every quoted or backslash-escaped character replaced by `_`, so operator checks
  // see only what the shell parses as syntax (`grep "a & b"` has no `&`). null when a quote is open.
  function unquoted(s) {
    var out = "", q = "";
    for (var i = 0; i < s.length; i++) {
      var c = s[i];
      if (c === "\\" && q !== "\x27") { out += "__"; i++; continue; }
      if (q) { if (c === q) { q = ""; out += c; } else out += "_"; continue; }
      if (c === "\x27" || c === "\"") q = c;
      out += c;
    }
    return q ? null : out;
  }
  // GNU tools take any unambiguous prefix of a long option (`sort --outp` is `--output`, `sed --in`
  // is `--in-place`: measured 2026-10-26), so a long option matches every denied name it prefixes.
  function longOpt(args, names) {
    for (var i = 0; i < args.length; i++) {
      var m = args[i].match(/^--([^=]+)/); if (!m) continue;
      for (var k = 0; k < names.length; k++) if (names[k].indexOf(m[1]) === 0) return "--" + names[k];
    }
    return "";
  }
  function some(args, re) { for (var i = 0; i < args.length; i++) if (re.test(args[i])) return args[i]; return ""; }
  function operands(args) { return args.filter(function (a) { return !/^-/.test(a); }); }
  // Tools where a word starting with `-` changes what runs or what is written: an unquoted glob in
  // their arguments can expand to a file named like an option (measured 2026-10-26: a file named
  // `--pre=sh` made `rg x *` run sh on each file).
  var GLOB_SENSITIVE = { sed:1, sort:1, rg:1, find:1, awk:1, xargs:1, uniq:1 };
  // Every unquoted `>` is a redirect operator (`>`, `>>`, `>|`, `&>`, `N>`, `<>`); its target must be
  // the scratchpad or /dev/null, and `>&N` / `>&-` fd dups are fine. Scanning the whole command
  // instead of matching a prefix pattern per segment closes `1&>file` and `>|file` (measured 2026-10-26).
  function redirects(shell, bare, noScratch) {
    for (var i = bare.indexOf(">"); i >= 0; i = bare.indexOf(">", i + 1)) {
      if (bare[i - 1] === ">") continue;
      var k = i + 1;
      if (bare[k] === ">" || bare[k] === "|") k++;
      var dup = bare[k] === "&"; if (dup) k++;
      while (k < bare.length && (bare[k] === " " || bare[k] === "\t")) k++;
      var e = k;
      while (e < bare.length && !/[\s;&|<>()]/.test(bare[e])) e++;
      var t = shell.slice(k, e).replace(/["\x27\\]/g, "");
      if (dup && /^(\d+|-)$/.test(t)) continue;
      if (t === "/dev/null" || (isScratch(t) && !noScratch)) continue;
      return "redirect to " + (t || "nothing") + (noScratch ? " (fact-checker writes nothing: only /dev/null)" : " (only the session scratchpad or /dev/null)");
    }
    return "";
  }

  // Index of the first `<<` that bash parses as an operator: outside quotes and not escaped, with the
  // same quote rules as unquoted(). `<<<` (a here-string) is skipped. -1 when there is none.
  function heredocAt(s) {
    var q = "";
    for (var i = 0; i < s.length; i++) {
      var c = s[i];
      if (c === "\\" && q !== "\x27") { i++; continue; }
      if (q) { if (c === q) q = ""; continue; }
      if (c === "\x27" || c === "\"") { q = c; continue; }
      if (c === "<" && s[i + 1] === "<") { if (s[i + 2] === "<") { i += 2; continue; } return i; }
    }
    return -1;
  }

  function verdict(cmd, cwd, who) {
    // 1. Split off a heredoc body: it is script content, scanned for nothing. Only one shape is
    //    modelled, and anything else is denied: an unquoted `<<` (heredocAt) followed by one quoted
    //    word, `<<\x27EOF\x27` or `<<"EOF"`, that ends the word, and a body that ends at the first line
    //    exactly equal to it. A `<<` inside quotes is no heredoc to bash (measured 2026-11-05: a
    //    quoted one hid a real command); `<<-` ends at a tab-indented line; `<<\x27E\x27X` ends at EX.
    var shell = cmd, at = heredocAt(cmd);
    if (at >= 0 && who === "fact-checker") return "a heredoc (fact-checker writes nothing and runs read-only git only)";
    if (at >= 0) {
      var rest = cmd.slice(at);
      if (/^<<-/.test(rest)) return "<<- heredoc (it ends at a tab-indented line); use <<\x27EOF\x27";
      var un = rest.match(/^<<\s*([A-Za-z_][A-Za-z0-9_]*)/);
      if (un) return "unquoted heredoc (<<" + un[1] + ") expands shell inside the script; use <<\x27" + un[1] + "\x27";
      var m = rest.match(/^<<\s*(["\x27])([A-Za-z_][A-Za-z0-9_]*)\1(?=[ \t;&|<>)]|\n)[^\n]*\n/);
      if (!m) return "heredoc shape not modelled (only <<\x27WORD\x27 or <<\"WORD\" ending the word)";
      // The body starts after the logical line, so the header line must end where it ends: no quote
      // left open and no backslash-newline (either would start the body later than the split here).
      var hl = rest.slice(0, m[0].length - 1);
      if (unquoted(hl) === null || /\\$/.test(hl)) return "heredoc header line continues onto the next line (open quote or trailing backslash)";
      var head = at + m[0].length, lines = cmd.slice(head).split("\n"), n = -1;
      for (var li = 0; li < lines.length; li++) if (lines[li] === m[2]) { n = li; break; }
      if (n < 0) return "heredoc without a line that is exactly its terminator " + m[2];
      shell = cmd.slice(0, head - 1) + (n + 1 < lines.length ? "\n" + lines.slice(n + 1).join("\n") : "");
      if (/<</.test(shell.slice(at + 2))) return "more than one heredoc";
    }
    // 2. No expansion or substitution anywhere in the shell part.
    if (/\$\(|`|\$\{|\$[A-Za-z_]/.test(shell)) return "command substitution or variable expansion";
    if (/^\s*[A-Za-z_][A-Za-z0-9_]*=/.test(shell)) return "environment assignment";
    // 3. Syntax the split below does not model, looked for outside quotes: a lone `&` runs the next
    //    command unchecked, and `<(…)` / `>(…)` run one inside an argument (measured 2026-10-26).
    var bare = unquoted(shell);
    if (bare === null) return "unbalanced quotes";
    // Every check below reads `bare`, so it trusts unquoted() to end each quote where bash does. A
    // comment is where they part (bash ignores a quote after `#`), so a word-initial unquoted `#` is
    // denied rather than modelled.
    if (/(^|[\s;&|()])#/.test(bare)) return "a shell comment (#): write the command without it";
    if (/[<>]\(/.test(bare)) return "process substitution <(…) / >(…)";
    if (/&/.test(bare.replace(/&&|[<>]&(\d+|-)|&>>?/g, ""))) return "a lone & (it would run the next command unchecked)";
    if (/\$["\x27]/.test(bare)) return "$\x27…\x27 / $\"…\" quoting (its escapes hide what the program receives)";
    if (/\{[^\s}]*(,|\.\.)/.test(bare)) return "brace expansion {a,b} / {1..3} (it turns one word into several)";
    var rd = redirects(shell, bare, who === "fact-checker"); if (rd) return rd;
    // 4. Every segment of a compound command must pass. Separators are found in `bare`, so a `;`,
    //    `|` or `&&` inside quotes stays in its word (a quote with `;` was split and denied:
    //    measured 2026-11-06). `bare` has the length of `shell`, so its indices cut `shell`.
    var segs = [], seps = [], from = 0;   // seps[i]: the separator after segs[i] ("" at the end)
    for (var k = 0; k < bare.length; k++) {
      var two = bare.substr(k, 2);
      if (two === "&&" || two === "||") { segs.push(shell.slice(from, k)); seps.push(two); from = k + 2; k++; }
      else if (bare[k] === "\n" || bare[k] === ";" || bare[k] === "|") { segs.push(shell.slice(from, k)); seps.push(bare[k]); from = k + 1; }
    }
    segs.push(shell.slice(from)); seps.push("");
    var last = -1; for (var q = 0; q < segs.length; q++) if (segs[q].trim()) last = q;
    var cwdScratch = false;
    for (var i = 0; i < segs.length; i++) {
      var s = segs[i].trim(); if (!s) continue;
      var r = checkSegment(s, cwdScratch, cwd, who); if (r !== "allow") return r;
      if (!/^cd(\s|$)/.test(s)) continue;
      // A cd moves later commands only where bash surely ran it, in this shell, before them: not after
      // | or || (a subshell, or skipped), not before | (a subshell), and with only && or | after it
      // (after ; || or a newline the rest also runs when the cd failed, in the old directory).
      // Security review of 3c4a885, 2026-11-06: `cd <root> | bash <relative verify-quote>` ran the
      // scratchpad copy while the gate resolved the root one.
      var before = i ? seps[i - 1] : "";
      if (before === "|" || before === "||") return "cd after | or || (it runs in a subshell or not at all); start with cd <path> &&";
      for (var q2 = i; q2 < last; q2++)
        if (!(seps[q2] === "&&" || (q2 > i && seps[q2] === "|"))) return "after a cd, join commands with && (and | after the first one): with ; || or a newline they also run in the old directory when the cd fails";
      var cdm = s.match(/^cd\s+(\S+)$/); if (!cdm) return "cd takes exactly one path";
      var tgt = cdm[1].replace(/^["\x27]|["\x27]$/g, "");
      if (!/^\//.test(tgt)) return "cd to a relative path (CDPATH can send it elsewhere); give the absolute path";
      if (isScratch(cdm[1])) { cwdScratch = true; cwd = path.posix.normalize(tgt); }
      else if (isRoot(cdm[1], cwd)) { cwd = projectRoot(); cwdScratch = false; }
    }
    return "allow";
  }

  function real(p) { try { return fs.realpathSync(p); } catch (e) { return ""; } }
  // related_repos of .claude/project.md, read as hooks/lib/project-config.cjs reads the json harness block.
  function relatedRepos() {
    try {
      var md = fs.readFileSync(path.join(projectRoot(), ".claude", "project.md"), "utf8");
      var m = md.match(/```json harness\s*\n([\s\S]*?)\n```/), v = m && JSON.parse(m[1]).related_repos;
      return Array.isArray(v) ? v.filter(function (r) { return r && typeof r.path === "string" && r.path; }) : [];
    } catch (e) { return []; }
  }
  // Where fact-checker may run git, by realpath: "related" inside a related_repos path (the path or a
  // folder under it: git finds that repo from there; the project root listed there is never related),
  // "this" for this repo (the root, a folder under it, or a linked worktree whose .git file points into
  // <root>/.git/worktrees/), "" for anywhere else. When both the root and a related path hold the folder,
  // the deeper one wins, so a related repo under the root keeps the narrow list (final review, 2026-12-11).
  function factDirKind(dir) {
    var d = real(dir), root = real(projectRoot());
    if (!d || !root || /^\/tmp\/claude-/.test(d + "/")) return "";
    var inRoot = d === root || d.indexOf(root + "/") === 0, rel = "";
    relatedRepos().forEach(function (r) {
      var rr = real(path.resolve(root, r.path));
      if (rr && rr !== root && (d === rr || d.indexOf(rr + "/") === 0) && rr.length > rel.length) rel = rr;
    });
    if (rel && (!inRoot || rel.length > root.length)) {
      // the branches related_repos configures for that path (two entries may share it): readiness fetched each
      factBranches = relatedRepos().filter(function (r) { return real(path.resolve(root, r.path)) === rel; })
        .map(function (r) { return String(r.branch || ""); }).filter(function (b) { return /^[A-Za-z0-9._\/-]+$/.test(b); });
      factRepo = rel;
      return "related";
    }
    if (inRoot) return "this";
    try {
      var g = fs.readFileSync(path.join(d, ".git"), "utf8").match(/^gitdir:\s*(.+?)\s*$/m), wt = g && real(path.resolve(d, g[1]));
      if (wt && wt.indexOf(real(path.join(root, ".git")) + "/worktrees/") === 0) return "this";
    } catch (e) {}
    return "";
  }
  // Shell words as bash splits them ("a b" is one), quotes and backslashes removed.
  function shellWords(t) {
    var out = [], re = /(?:"[^"]*"|\x27[^\x27]*\x27|\\\S|[^\s"\x27\\])+/g, m;
    while ((m = re.exec(t))) out.push(m[0].replace(/["\x27\\]/g, ""));
    return out;
  }
  // git grep in a related repo must search an origin/ tree-ish, never its working tree or index: flag-only
  // options (an option that takes a word could hide the operands), then exactly <pattern> <origin/…> and
  // `--` right after the tree-ish: with `--` git refuses a word that is no revision instead of reading it
  // as a path (origin/main2), and the words after it (paths, a redirect) are not operands. The tree-ish is
  // plain characters (no glob), and the segment holds no backslash (`foo\ origin/main` is one word to bash).
  var GREP_TREEISH = /^origin\/[A-Za-z0-9._\/-]+(?:[~^]\d*)*(:[^*?\[]*)?$/;
  var GREP_FLAGS = /^(-[nilLcwEFGPIhHoqvza]+|-[ABC]\d+|--(line-number|ignore-case|word-regexp|files-with-matches|files-without-match|count|extended-regexp|fixed-strings|basic-regexp|perl-regexp|name-only|full-name|column|heading|break|text|no-color)|--(context|after-context|before-context)=\d+)$/;
  function relatedGrepOk(sub) {
    if (/\\/.test(sub)) return false;
    var w = shellWords(sub).slice(1), ops = [], i;
    for (i = 0; i < w.length && w[i] !== "--"; i++) {
      if (/^-/.test(w[i])) { if (!GREP_FLAGS.test(w[i])) return false; } else ops.push(w[i]);
    }
    return ops.length === 2 && GREP_TREEISH.test(ops[1]) && fetchedRef(ops[1]) && w[i] === "--" && w[i - 1] === ops[1];
  }
  // Wave 2 (B1, acceptance 2026-12-14): the readiness agent fetches only origin/<branch> of each related_repos
  // entry, so every other ref of a related repo (another remote branch, a local branch, a tag, HEAD, the
  // reflog) is as old as the last manual fetch, and the checker took such refs as current. In a related repo a
  // revision is origin/<a branch configured for that path>, then any ~n / ^n, then an optional :<path>.
  var factBranches = [], factRepo = "";   // set by factDirKind for the related path a command runs in
  function fetchedRef(w) {
    var c = w.indexOf(":"), ref = (c < 0 ? w : w.slice(0, c)).replace(/(?:[~^]\d*)+$/, "");
    return factBranches.some(function (b) { return ref === "origin/" + b; });
  }
  // A commit hash: 7 to 40 hex digits that no ref of that repo is named (git would take the ref first; fix
  // round 1: `show <a short number>` read a local branch). Loose refs by the names git tries, and any packed ref ending
  // in /<word>; the git dir is <repo>/.git, or the one its .git file names (and its commondir), or the path
  // itself for a bare repo (it holds HEAD). Fails closed (fix round 2): no git dir to read, or a reftable one.
  function hashOk(w) {
    if (!/^[0-9a-fA-F]{7,40}$/.test(w)) return false;
    var gd = path.join(factRepo, ".git"), dirs = [];
    try {
      if (fs.statSync(gd).isFile()) {
        var m = fs.readFileSync(gd, "utf8").match(/^gitdir:\s*(.+?)\s*$/m); if (!m) return false; gd = path.resolve(factRepo, m[1]);
      }
    } catch (e) { if (!fs.existsSync(path.join(factRepo, "HEAD"))) return false; gd = factRepo; }
    if (fs.existsSync(path.join(gd, "reftable"))) return false;
    dirs.push(gd);
    try { dirs.push(path.resolve(gd, fs.readFileSync(path.join(gd, "commondir"), "utf8").trim())); } catch (e) {}
    for (var i = 0; i < dirs.length; i++) {
      var names = [w, "refs/" + w, "refs/heads/" + w, "refs/tags/" + w, "refs/remotes/" + w];
      for (var k = 0; k < names.length; k++) if (fs.existsSync(path.join(dirs[i], names[k]))) return false;
      try { if (fs.readFileSync(path.join(dirs[i], "packed-refs"), "utf8").split("\n").some(function (l) { return l.slice(-(w.length + 1)) === "/" + w; })) return false; } catch (e) {}
    }
    return true;
  }
  // Options that make log/show/rev-parse/merge-base read refs other than the ones named (prefixes count: --al is --all).
  var REF_OPTS = ["all", "branches", "remotes", "tags", "glob", "exclude", "reflog", "walk-reflogs", "bisect",
    "alternate-refs", "stdin", "indexed-objects", "exclude-hidden", "single-worktree", "fork-point", "ancestry-path", "merge"];
  var COUNT = /^(-\d+|-n\d+|--max-count=\d+)$/;
  // The words of a related-repo show / log / ls-tree / rev-parse / merge-base, redirects left out (their
  // targets are checked by redirects()): "" when every revision is a fetched ref, else why not.
  function relatedRevsWhy(sub) {
    if (/\\/.test(sub)) return "a backslash in a related-repo command (bash and this gate would split it differently)";
    var raw = sub.match(/(?:"[^"]*"|\x27[^\x27]*\x27|[^\s"\x27])+/g) || [], w = [], i;
    for (i = 0; i < raw.length; i++) {
      if (/^(\d*|&)[<>]/.test(raw[i])) { if (/^(\d*|&)(>>?|<)&?$/.test(raw[i])) i++; continue; }
      w.push(raw[i].replace(/["\x27]/g, ""));
    }
    var cmd = w[0], args = w.slice(1), dd = args.indexOf("--"), before = dd < 0 ? args : args.slice(0, dd);
    var opts = before.filter(function (a) { return /^-/.test(a); }), ops = before.filter(function (a) { return !/^-/.test(a); }), hit;
    if ((hit = longOpt(opts, REF_OPTS))) return "git " + cmd + " " + hit + " reads refs the readiness agent never fetched";
    if ((cmd === "log" || cmd === "show") && some(opts, /^-[a-z]*g[a-z]*$/)) return "git " + cmd + " -g reads the reflog";
    if (cmd === "ls-tree") ops = ops.slice(0, 1);            // after the tree-ish, ls-tree takes paths
    if (cmd === "merge-base" && (dd >= 0 || opts.some(function (o) { return o !== "--is-ancestor"; })))
      return "git merge-base takes no option but --is-ancestor and no -- in a related repo";
    var counts = opts.filter(function (o) { return COUNT.test(o); });
    if (cmd === "show" && ops.length === 1 && hashOk(ops[0])) return "";   // reading a commit
    if (cmd === "log" && ops.length === 1 && hashOk(ops[0]) && counts.length === 1 &&
      Number(counts[0].replace(/^(-n|--max-count=|-)/, "")) === 1) return "";   // reading one commit: exactly one count, 1
    if (cmd === "merge-base" && opts.length === 1 && ops.length === 2 && hashOk(ops[0]) &&
      fetchedRef(ops[1]) && ops[1].indexOf(":") < 0) return "";   // whether a commit landed on the fetched branch
    if (!ops.length) return "git " + cmd + " with no revision reads HEAD, not the fetched ref";
    for (var k = 0; k < ops.length; k++) if (!fetchedRef(ops[k])) return "\x27" + ops[k] + "\x27 is not the fetched ref";
    return "";
  }
  function factSegment(s, cwd, args) {
    var gm = s.match(GIT_C);
    if (!gm) return "fact-checker runs read-only git only (diff, log, show, grep, ls-tree, ls-files, rev-parse, merge-base, status), one git command per segment: read files with Read and search with Grep";
    var sub = s.slice(gm[0].length);
    if (/^grep(\s|$)/.test(sub)) { if (some(args, /^-[a-zA-Z]*O/) || longOpt(args, ["open-files-in-pager"])) return "git grep -O runs a program"; }
    else if (!GIT_RO.test(sub) && !/^ls-tree(\s|$)/.test(sub)) return "git \x27" + (sub.split(/\s+/)[0] || "") + "\x27 is not read-only (fact-checker never fetches, checks out or pulls: the readiness agent fetched each related repo before dispatching it)";
    if (/--output/.test(s)) return "git --output writes a file";
    var dir = cwd, cre = /-C\s+("[^"]*"|\x27[^\x27]*\x27|[^\s"\x27]+)/g, cm;
    while ((cm = cre.exec(gm[1]))) dir = path.posix.resolve(dir, cm[1].replace(/^["\x27]|["\x27]$/g, ""));
    if (!real(dir)) return "git in " + dir + ": that path does not exist (a related repo with fetch: missing has nothing to read: its claims are unverified)";
    var kind = factDirKind(dir);
    if (!kind) return "git in " + dir + ": fact-checker runs git only in this repo (its root, a folder under it, or a worktree of it) and in a related_repos path of .claude/project.md";
    if (kind === "related") {
      if (!/^(show|log|grep|ls-tree|rev-parse|merge-base)(\s|$)/.test(sub)) return "git \x27" + (sub.split(/\s+/)[0] || "") + "\x27 in a related repo (status, diff and ls-files rewrite its .git/index); there only show, log, ls-tree, rev-parse, merge-base and grep <pattern> origin/<branch> --";
      if (/^grep(\s|$)/.test(sub)) { if (!relatedGrepOk(sub)) return "git grep in a related repo must read origin/<branch>, a branch related_repos configures for that path, not its working tree: git -C <path> grep [-n -i -w -l -c -E -F …] <pattern> origin/<branch> -- [<paths>] (-- right after the tree-ish; no backslash, no glob in it, no -e, -f or other option that takes a word)"; }
      else { var why = relatedRevsWhy(sub); if (why) return why + ": in a related repo every revision is the fetched ref, origin/<branch> of a branch related_repos configures for that path (here " + (factBranches.map(function (b) { return "origin/" + b; }).join(", ") || "none") + "), optionally with ~n, ^n or :<path>; paths go after --, an option and its value in one word (-n5, --format=…); no other ref, no HEAD, no --all, --branches, --remotes, --tags or --glob; a commit hash only as merge-base --is-ancestor <hash> origin/<branch>, show <hash> or log -1 <hash>"; }
    }
    return "allow";
  }

  function checkSegment(s, cwdScratch, cwd, who) {
    var research = who === "research-critic" || who === "research-judge";
    var w = s.split(/\s+/), cw = w[0];
    // The arguments as the program receives them: quotes and backslashes removed (`\x27-i\x27` is -i).
    var args = s.replace(/["\x27\\]/g, "").split(/\s+/).slice(1), hit;
    if (who === "fact-checker") return factSegment(s, cwd, args);
    if (cw === "timeout") { w = w.slice(1); while (w.length && /^-|^\d/.test(w[0])) w = w.slice(1); return checkSegment(w.join(" "), cwdScratch, cwd, who); }
    if (research && cw === "bash") {
      var vm = s.match(VQ_CMD);
      if (!vm || !VQ_PATH.test(vm[1]) || /(^|\/)\.\.(\/|$)/.test(vm[1]) || !vqPinned(vm[1], cwd)) return "bash is allowed only as bash .claude/scripts/verify-quote.sh <url> \x27<quote>\x27 (the project\x27s own script, no .. in the path, exactly two arguments, no unquoted glob; an apostrophe in the quote is \x27don\x27\\\x27\x27t\x27). From any other directory use the absolute path, bash " + path.join(projectRoot(), ".claude/scripts/verify-quote.sh") + " …, or cd " + projectRoot() + " first";
      return "allow";
    }
    if (cw === "git") {
      var gm = s.match(GIT_C), sub = gm ? s.slice(gm[0].length) : "";
      var grepOk = research && /^grep(\s|$)/.test(sub);
      if (grepOk && (some(args, /^-[a-zA-Z]*O/) || longOpt(args, ["open-files-in-pager"]))) return "git grep -O runs a program";
      if (!grepOk && !GIT_RO.test(sub)) return "git \x27" + (sub.split(/\s+/)[0] || "") + "\x27 is not read-only";
      // Every path a hunter may write is under /tmp/claude-, and a repo there can carry a .git/config
      // whose core.fsmonitor runs on `git status` (measured 2026-10-26). Resolve where git will run.
      if (cwdScratch) return "git run from the scratchpad (a repo written there can execute its config)";
      var dir = cwd, cre = /-C\s+("[^"]*"|\x27[^\x27]*\x27|[^\s"\x27]+)/g, cm;
      while ((cm = cre.exec(gm[1]))) dir = path.posix.resolve(dir, cm[1].replace(/^["\x27]|["\x27]$/g, ""));
      if (/^\/tmp\/claude-/.test(path.posix.normalize(dir) + "/")) return "git against " + dir + " (a repo under /tmp/claude- can execute its config)";
      if (/--output/.test(s)) return "git --output writes a file";
      return "allow";
    }
    if (cw === "node" || cw === "python3") {
      var nargs = w.slice(1);
      if (cw === "python3") { if (nargs[0] !== "-I") return "python3 without -I (isolated mode)"; nargs = nargs.slice(1); }
      if (!nargs.length || /^-/.test(nargs[0])) return cw + " with a flag or inline code instead of a scratchpad script";
      var p = nargs[0];
      if (isScratch(p)) return "allow";
      if (cwdScratch && !/^\//.test(p) && !/(^|\/)\.\.(\/|$)/.test(p)) return "allow";
      return cw + " script outside the session scratchpad: " + p;
    }
    if (cw === "cd" || cw === "mkdir" || cw === "tee") {
      // Every path operand counts: `tee <repo file> <scratchpad file>` wrote the repo file (measured 2026-10-26).
      if (cw === "mkdir" && args[0] !== "-p") return "mkdir without -p";
      var ops = operands(args);
      if (!ops.length) return cw + " without a scratchpad path";
      if (cw === "cd" && ops.length === 1 && isRoot(ops[0], cwd)) return "allow";
      for (var o = 0; o < ops.length; o++) if (!isScratch(ops[o])) return cw + " outside the session scratchpad: " + ops[o];
      return "allow";
    }
    if (!FILTERS[cw]) return "command \x27" + cw + "\x27 is not on the read-only list";
    if (GLOB_SENSITIVE[cw]) {
      var sb = unquoted(s);
      if (sb === null) return "unbalanced quotes";
      if (/[*?[]/.test(sb)) return "unquoted glob in " + cw + " arguments (a file named like an option, e.g. --pre=sh or -i, would become one); quote it, or name the files";
    }
    if (cw === "sed") {
      // --sandbox makes sed itself refuse e (run a command), r and w (files), and the s///e and s///w
      // flags. It must come first: after a `--` it is a file name, and e ran (measured 2026-10-26).
      if (args[0] !== "--sandbox") return "sed without --sandbox as its first argument (sed --sandbox -n \x271,20p\x27 <file>)";
      if (some(args, /^-[a-zA-Z]*i/) || longOpt(args, ["in-place"])) return "sed -i edits in place";
    }
    if (cw === "sort" && (hit = longOpt(args, ["output", "compress-program"]) || (some(args, /^-[a-zA-Z]*o/) ? "-o" : ""))) return "sort " + hit + " writes a file or runs a program";
    if (cw === "rg" && (hit = longOpt(args, ["pre", "pre-glob", "hostname-bin"]))) return "rg " + hit + " runs a program";
    if (cw === "uniq" && operands(args).filter(function (a) { return !/^\d+$/.test(a); }).length > 1) return "uniq with a second file writes it";
    if (cw === "find" && args.some(function (a) { return FIND_ACTIONS[a]; })) return "find with a writing or executing action";
    if (cw === "awk") {
      // gawk -f/-i/-l/-E load code and -o/-p/-d write files; `@f()` calls system() indirectly and
      // @load/@include load code (measured 2026-10-26: `f = "sys" "tem"; @f(…)` ran).
      if ((hit = some(args, /^-[^Fv-]|^--./))) return "awk option " + hit + " (only -F and -v)";
      // `|` too: `print | "cmd"`, `"cmd" | getline` and gawk `|&` run a command (measured 2026-11-06).
      // An alternation /a|b/ is denied with it; use grep -E for that.
      if (/[>|@]|system\s*\(/.test(args.join(" "))) return "awk program writes or executes (>, |, system() or @); for /a|b/ use grep -E";
    }
    if (cw === "xargs") {
      // Only options that take no argument, or a number: one that takes a word (-I, -d, -a, -E, …)
      // made that word look like the command (measured 2026-10-26: `xargs -I cat sh -c …` ran sh).
      var a = args, k = 0;
      while (k < a.length && /^-/.test(a[k])) {
        if (/^(-0|-r|-t|-x|--null|--no-run-if-empty|--verbose|--exit)$/.test(a[k])) k++;
        else if (/^-[nPLs]\d+$|^--(max-args|max-procs|max-lines|max-chars)=\d+$/.test(a[k])) k++;
        else if (/^-[nPLs]$/.test(a[k]) && /^\d+$/.test(a[k + 1] || "")) k += 2;
        else return "xargs option " + a[k] + " (only -0 -r -t -x and numeric -n/-P/-L/-s)";
      }
      if (!XARGS_OK[a[k]]) return "xargs onto \x27" + (a[k] || "") + "\x27 (only sha256sum, wc, grep, cat)";
    }
    return "allow";
  }
' 2>/dev/null)

[ -z "$VERDICT" ] && deny "could not read the tool call (malformed input or node unavailable)"
[ "$VERDICT" = "allow" ] && exit 0
case "$VERDICT" in FC:*)
  echo "review-bash-gate: DENIED — ${VERDICT#FC:}. The fact checker runs read-only git only, in this repo and, by -C, in a related_repos path, where only show, log, ls-tree, rev-parse, merge-base and grep <pattern> origin/<branch> -- pass (policy: .claude/agents/fact-checker.md § Boundaries; this is policy, not an error — do not retry the same command)" >&2
  exit 2 ;;
esac
deny "$VERDICT"
