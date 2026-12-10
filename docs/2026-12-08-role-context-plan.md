# Role context: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** each subagent starts with the rule text its role acts on, injected by a hook, and the
narrow agents stop loading the shared instructions.

**Architecture:**
- A `SubagentStart` hook, registered four times (chunks 1–4), reads `agent_type`, looks the role
  up in `hooks/role-context.json` and emits that role's files as `additionalContext`, whole
  files packed into chunks of at most 9,000 bytes.
- Narrow agents carry `omitClaudeMd: true`; the four team peers keep the shared instructions and
  receive a new `guides/team-contract.md`.
- `CLAUDE.md` shrinks to an index; `harness-check` § 5m holds the matrices and three ceilings;
  `install.sh` warns about files too large to inject.

**Tech Stack:** bash (`install.sh`, `harness-check.sh`, the hook wrapper), Node ≥18 CommonJS
(`.cjs`), Python 3 standard library (`scripts/dispatch-load.py`), Markdown with YAML frontmatter.

**Spec:** [2026-12-08-role-context-design.md](./2026-12-08-role-context-design.md) (approved
2026-12-08). Executors read it; this plan does not repeat its reasoning. Session scripts and
probe recipes: [2026-12-08-role-context-evidence/](./2026-12-08-role-context-evidence/).

## Global Constraints

- **Branch:** `feat/role-context`, created on the owner's go. Never commit on `main`. Never
  push. `git switch` / `git restore`, never `git checkout`.
- **Commits:** conventional subjects as in `git log` (`feat(harness): …`). The message ends with
  the `Co-Authored-By:` line only, no session link.
- **Public repo:** no adopting project's name, path or ticket anywhere, including measured
  output. `bash scripts/leak-check.sh` prints `clean` before every commit.
- **Test command:** `bash core/scripts/harness-check.sh` from the repo root, 300 s timeout;
  baseline `harness-check: ALL GREEN` on `main`. One section:
  `bash core/scripts/harness-check.sh 2>/dev/null | sed -n '/== 5m/,/== 6/p'`.
- **Red first:** every new check is added and seen to FAIL before the change that makes it pass.
- **Agent files load at session start:** test agent, hook and `settings.json` changes in a fresh
  `claude -p`, never in the session that edited them.
- **Requires** Claude Code ≥ 2.1.271 for `omitClaudeMd`.
- **Sizes are UTF-8 bytes.** The design says characters; the probes used ASCII, so bytes are the
  stricter reading of the measured cap. Messages keep the design's word "characters".
- **Exact names** (spell them exactly):
  - files `hooks/role-context.sh`, `hooks/lib/role-context.cjs`, `hooks/role-context.json`,
    `guides/team-contract.md`, `guides/harness-maintenance.md`, `scripts/dispatch-load.py`;
  - limits `CHUNK_MAX = 9000`, `CHUNKS = 4`;
  - map words `project-always`, `root-claude-md`;
  - chunk header: `These harness files are already in your context (injected at dispatch). Do
    not Read them again.` (one line);
  - file separator: `=== <path> ===`, path relative to the repo root (`.claude/rules/…`,
    `CLAUDE.md`);
  - fallback line: `Read <path> before you start.`
  - fallback for a role without Read: `Role context missing: <paths, comma-separated>. Put
    "role_context: missing" in your report.` (one line);
  - log `.claude/logs/role-context.log`;
  - installer lines:
    `  warning: root CLAUDE.md is <n> characters, over the 9,000 a hook can inject: review agents are told to Read it instead. Split it, or move sections into rules/project/.`
    `  warning: <path> is <n> characters, over the 9,000 a hook can inject: review agents are told to Read it instead. Split it.`
    `  warning: the review agents' files need more than four chunks: <paths> are left out and named for reading.`
    `  role context: web-reader, searcher, writer, runner receive rules/project/guides-index.md only (no other load: always project rule)`
    `  role context: Claude Code <version> ignores omitClaudeMd (needs 2.1.271): the saving is inactive`
  - ceilings: `CLAUDE.md` 6,500; `guides/team-contract.md` 8,500; no core file in the map over
    9,000 minus the header.
- **No lost instruction** (design Acceptance 1): each task that moves text ends with a review of
  the old file against its two halves, before the commit.

## Review Focus

1. **The hook's stdin is not what it expects:** empty, not JSON, no `agent_type`, or a plugin
   agent such as `pr-review-toolkit:code-reviewer`. It emits nothing and exits 0. Pinned in Task 2.
2. **A file with non-ASCII text** (a Vietnamese root `CLAUDE.md`): 5,000 two-byte characters are
   10,000 bytes, so the file is named for reading, never injected or cut. Pinned in Task 2.
3. **A mapped file whose frontmatter never closes, or with CRLF line ends:** it is injected whole
   and unchanged, not emptied by the stripper. Pinned in Task 2.
4. **A `settings.json` that already has someone's `SubagentStart` hook:** `--update` keeps it and
   adds the four entries once; a second `--update` adds nothing. Pinned in Task 2.
5. **An agent name with no file under `.claude/agents/`** (a user-level agent that shares a mapped
   name): its tools are unknown, so it is treated as having Read. Pinned in Task 2.

---

### Task 1: The measurement script and the baseline

**Files:**
- Create: `scripts/dispatch-load.py` (from `docs/2026-12-08-role-context-evidence/dispatch-load.py`)
- Create: `docs/2026-12-08-role-context-evidence/baseline.md`
- Modify: `README.md` (one line under the maintainer tools)

**Interfaces:**
- Produces: `python3 -I scripts/dispatch-load.py [--since YYYY-MM-DD] [--root DIR] [--agents DIR]`.
  Defaults: `--since` 30 days ago, `--root ~/.claude/projects`, `--agents core/agents` beside the
  script. Prints one row per agent type: `agent  n  T0` then the split columns, k tokens, sorted
  by T0. It prints no project name and writes no file.

- [ ] **Step 1:** Copy the evidence script; add the three flags with `argparse`; delete the
  project column and the JSON dump.
- [ ] **Step 2: Verify.** Run `python3 -I scripts/dispatch-load.py --since 2026-12-03`.
  Expected: `planner … 62.8`, `coder … 57.9`, `adversarial-reviewer … 43.3` (the design's
  numbers, while those transcripts exist), no path in the output, `git status` shows no new file
  besides the script.
- [ ] **Step 3:** Write `baseline.md`: the two tables (`--since 2026-12-03`, `--since 2026-11-01`)
  as printed, with the date and the Claude Code version.
- [ ] **Step 4:** `bash scripts/leak-check.sh` → `clean`. Commit `feat(harness): dispatch-load.py measures what each agent loads at dispatch`.

### Task 2: The hook, its map and § 5m

**Files:**
- Create: `core/hooks/role-context.sh`, `core/hooks/lib/role-context.cjs`, `core/hooks/role-context.json` (`{}`)
- Modify: `core/settings.json`, `core/scripts/harness-check.sh` (new § 5m after § 5l), `install.sh` (`ensure_ignore`: add `.claude/logs/`)

**Interfaces:**
- Produces, `role-context.cjs`:
  - `node role-context.cjs <chunk>` with the `SubagentStart` JSON on stdin and
    `CLAUDE_PROJECT_DIR` set: prints
    `{"hookSpecificOutput":{"hookEventName":"SubagentStart","additionalContext":"<text>"}}`, or
    nothing when that chunk is empty. Always exit 0.
  - `node role-context.cjs --plan <agent>`: one line per resolved file,
    `<where>\t<bytes>\t<path>`, where `<where>` is a chunk number, `read` (fits no chunk) or
    `missing`. Tasks 3–5 and `install.sh` use this; nothing else computes packing.
- `role-context.sh <chunk>`: `exec node "$(dirname "$0")/lib/role-context.cjs" "$1"`, and exit 0
  with no output when `node` is absent.
- Packing: resolve the role's entries in list order (`*` expands sorted; `project-always` =
  `rules/project/*.md` whose frontmatter has the line `load: always`, `guides-index.md` first,
  the rest sorted; `root-claude-md` = `$CLAUDE_PROJECT_DIR/CLAUDE.md`). Strip a leading
  frontmatter block only if it closes. First-fit into chunks 1–4: a chunk's bytes are the
  header, then per file the separator line, the body and a blank line. A file that fits none is
  `read`; its fallback line goes at the end of chunk 1 (chunk 1 reserves room for them).
- A role is "without Read" when `.claude/agents/<agent_type>.md` exists and its `tools:` line has
  no `Read` token.
- `settings.json`: one `SubagentStart` group, no matcher, four hooks with commands
  `"$CLAUDE_PROJECT_DIR"/.claude/hooks/role-context.sh 1` … `4`.

- [ ] **Step 1: Write § 5m, red.** Fixtures in a temp project (`$FX/.claude/…`, a fixture map
  passed by copying it to `$FX/.claude/hooks/role-context.json`). Checks, each an `ok`/`fail`:
  - `hooks/role-context.sh`, `lib/role-context.cjs`, `role-context.json` exist; the map parses;
  - `settings.json` registers exactly the four commands under `SubagentStart`;
  - a role mapped to two small files: chunk 1 is valid JSON, `hookEventName` is `SubagentStart`,
    the text starts with the header, has both `=== .claude/… ===` separators and each file's
    first heading once, no frontmatter line `load: always`; chunks 2–4 print nothing;
  - three files of 6,000 bytes each: they land in chunks 1, 2, 3; every chunk ≤ 9,000 bytes;
  - five files of 8,000 bytes: four chunks filled, the fifth is `read` in `--plan` and chunk 1
    ends with `Read <path> before you start.`;
  - a 9,500-byte file: `read`, never cut; a file of 5,000 `ế` characters: `read` (Review Focus 2);
  - `project-always` picks only `load: always` files, index first; `root-claude-md` picks the
    root file and not `.claude/CLAUDE.md`; a missing file is `missing` and silently skipped;
  - unclosed frontmatter and a CRLF file are injected byte-for-byte (Review Focus 3);
  - stdin empty, `not json`, `{}`, and `{"agent_type":"pr-review-toolkit:code-reviewer"}`: no
    output, exit 0 (Review Focus 1);
  - map file is `{` (unreadable): no output, exit 0, one line appended to the log;
  - a mapped role whose agent file has `tools: WebFetch, WebSearch` and an oversized file: the
    `Role context missing: …` line, not a `Read` line; a mapped name with no agent file gets the
    `Read` line (Review Focus 5);
  - an unmapped `agent_type`: nothing;
  - install fixture: `--update` on an install whose `settings.json` has a foreign `SubagentStart`
    hook keeps it and has the four entries once; a second `--update` changes nothing
    (Review Focus 4).
- [ ] **Step 2:** Run the section. Expected: FAIL on every line above.
- [ ] **Step 3:** Implement `role-context.cjs` and `role-context.sh`; add the `settings.json`
  group; create the map as `{}`; add `.claude/logs/` to `ensure_ignore`.
- [ ] **Step 4:** Run the section, then the whole check. Expected: § 5m all PASS, `ALL GREEN`.
- [ ] **Step 5: Probe four chunks for real** (recipe: [probes.md](./2026-12-08-role-context-evidence/probes.md) § Chunk probe). A throwaway
  project inside the repo with this hook, a fixture map of four 8,500-byte files and one
  `omitClaudeMd` agent; fresh `claude -p --model haiku`. Expected in the subagent transcript:
  all four file headings present, no `persisted` preview. If the fourth is cut, stop and report:
  the design falls back to three chunks. Delete the throwaway project.
- [ ] **Step 6:** leak-check; commit `feat(harness): role-context hook injects a role's files at dispatch`.

### Task 3: Review and research agents go narrow

**Files:**
- Modify: `core/agents/adversarial-reviewer.md`, `review-judge.md`, `research-critic.md`, `research-judge.md`; `core/hooks/role-context.json`; `core/scripts/harness-check.sh` (§ 5m, § 7)
- Create: `docs/2026-12-08-role-context-evidence/audit.md`

**Interfaces:**
- Consumes: the map format and `--plan` from Task 2.
- Produces: map entries `"<agent>": ["rules/research-discipline.md", "rules/packs/*/index.md", "project-always", "root-claude-md"]` for the four (pack indexes added after the final review).

- [ ] **Step 1: Audit.** In `audit.md`, one table per agent: every sentence of the eight core
  `load: always` rules the role acts on → `in agent file` / `injected` / `hook: <name>` /
  `moved`. A sentence with none of the first three is moved into the agent file in Step 4.
- [ ] **Step 2: Checks, red.** § 5m: each of the four has `omitClaudeMd: true` in its frontmatter
  and a map entry equal to the list above; no agent file with a map entry tells its role to Read
  a file the entry injects (grep each file for `Read` within the sentence naming
  `research-discipline.md` or `guides-index.md`); every literal map path exists in core and is
  ≤ 9,000 bytes minus the header. § 7 (research-discipline readers) follows the new wording.
- [ ] **Step 3:** Run. Expected: FAIL for the four agents.
- [ ] **Step 4:** Add the frontmatter key and the map entries. In each file replace the "Read
  `research-discipline.md`" and "Read … `guides-index.md`" instructions with one sentence: both
  are in your context, injected at dispatch, with the project's always-loaded rules and root
  `CLAUDE.md`; the instruction to Read each *guide* the index lists for the role stays.
- [ ] **Step 5:** Run the whole check. Expected: `ALL GREEN`.
- [ ] **Step 6: Measure.** In an installed test project (owner names it), fresh `claude -p`:
  dispatch each of the four once with a trivial brief. Expected per transcript: no instruction
  file except the injected ones, the injected headings present, first-call input ≤ 16k tokens
  plus that project's `project-always` and root `CLAUDE.md` bytes ÷ 2.58. Append the four
  numbers to `baseline.md` under "after Task 3".
- [ ] **Step 7:** leak-check; commit `feat(harness): review and research agents load their role's rules only`.

### Task 4: The helpers go narrow

**Files:**
- Modify: `core/agents/web-reader.md`, `searcher.md`, `writer.md`, `runner.md`; `core/hooks/role-context.json`; `core/scripts/harness-check.sh` (§ 5m, § 5c, § 5d); `docs/…-evidence/audit.md`

**Interfaces:**
- Produces: map entries `web-reader`, `searcher`, `writer` →
  `["rules/research-discipline.md", "rules/packs/*/index.md", "rules/project/guides-index.md"]` (pack
  indexes added after the final review); `runner` →
  `["rules/packs/*/index.md", "rules/project/guides-index.md"]`.

- [ ] **Step 1: Audit** the four, as in Task 3. Expected to move text for `runner` only
  (`multi-session.md` § 2b, own your processes); record the result either way.
- [ ] **Step 2: Checks, red:** the Task 3 checks extended to these four; `web-reader`'s file
  still says its project guides arrive in the brief; § 5c and § 5d follow the new wording.
- [ ] **Step 3:** Run. Expected: FAIL for the four.
- [ ] **Step 4:** Frontmatter, map entries, wording, and any sentence the audit moves.
- [ ] **Step 5:** Whole check `ALL GREEN`.
- [ ] **Step 6: Measure** as in Task 3 Step 6; expected first-call input ≤ 16k tokens each.
  For `web-reader`, also break the map on purpose in the test project and confirm its report
  carries `role_context: missing`; restore.
- [ ] **Step 7:** leak-check; commit `feat(harness): web-reader, searcher, writer and runner load their role's rules only`.

### Task 5: The installer's warnings

**Files:**
- Modify: `install.sh` (new `role_context_notice`, called after `esm_notice` in install and
  `--update`, and in `--doctor` before the harness-check line); `core/scripts/harness-check.sh` (§ 5m)

**Interfaces:**
- Consumes: `node "$DEST/hooks/lib/role-context.cjs" --plan adversarial-reviewer` with
  `CLAUDE_PROJECT_DIR` set to the target repo.
- Produces: the five installer lines of Global Constraints. Warnings never change the exit code.

- [ ] **Step 1: Checks, red** (install fixtures): root `CLAUDE.md` of 8,999 bytes → no warning;
  9,001 → the root warning with `<n>` printed as `9001`; a
  `load: always` project rule of 9,500 bytes → the path warning; a review role needing five
  chunks → the chunks warning naming the files left out; `--doctor` prints the helpers line
  when a `load: always` project rule other than the index exists, and not otherwise; with a
  stub `claude` on `PATH` printing `2.1.200`, `--doctor` prints the inactive line, with
  `2.1.271` it does not, with no `claude` it prints nothing.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement `role_context_notice` from the `--plan` output (`read` rows are the
  warnings; a `read` row whose bytes ≤ 9,000 belongs to the chunks warning).
- [ ] **Step 4:** Whole check `ALL GREEN`; leak-check; commit `feat(harness): install warns when a file is too large to inject`.

### Task 6: The team contract

**Files:**
- Create: `core/guides/team-contract.md`
- Modify: `core/guides/ai-workflow.md`; `core/agents/coder.md`, `tester.md`, `reviewer.md`, `planner.md`; `core/commands/planner.md`, `core/commands/feature-flow.md`; `core/hooks/role-context.json`; `core/CLAUDE.md` (guides table row); `core/scripts/harness-check.sh` (§ 5, § 5g, § 5k, § 5m)

**Interfaces:**
- Produces: map entries `coder`, `tester`, `reviewer`, `planner` → `["guides/team-contract.md"]`.
  No `omitClaudeMd` on these four.

- [ ] **Step 1: List the pinned tokens.** `grep -n 'ai-workflow' core/scripts/harness-check.sh`:
  every check that greps a section this task moves is listed in the commit body and repointed
  to `team-contract.md` in Step 4.
- [ ] **Step 2: Checks, red.** § 5m: `team-contract.md` exists, ≤ 8,500 bytes, has the headings
  `## Status block contract`, `## Unit tests — conditional policy`, `## Message shapes`,
  `## Questions`; `ai-workflow.md` has none of those headings and links to the contract; the
  four peers have the map entry and no "Read … `ai-workflow.md` for the shared contract";
  `commands/planner.md` and the inline path of `commands/feature-flow.md` name
  `guides/team-contract.md` to Read; the contract's consumers appear in the `CLAUDE.md` guides
  table.
- [ ] **Step 3:** Run. Expected: FAIL.
- [ ] **Step 4:** Move the four certain sections. For Iteration policy, Branch policy, and
  Blockers and decisions: move one only if a peer, not the lead, acts on it, and the ceiling
  holds; say which and why in the commit body. Update links, the consumers table, the peers'
  files (keep each payload block), the two commands, the map, and the checks from Step 1.
- [ ] **Step 5: No lost instruction.** `git show HEAD:core/guides/ai-workflow.md` against the two
  files: every sentence is in exactly one of them.
- [ ] **Step 6:** Whole check `ALL GREEN`. Fresh `claude -p` in the test project: dispatch
  `tester` on standby. Expected: `=== .claude/guides/team-contract.md ===` in its first call.
- [ ] **Step 7:** leak-check; commit `feat(harness): team peers receive their contract at dispatch`.

### Task 7: `CLAUDE.md` becomes an index

**Files:**
- Create: `core/guides/harness-maintenance.md`
- Modify: `core/CLAUDE.md`, `README.md`, pack indexes that link to `CLAUDE.md#packs`, `core/scripts/harness-check.sh` (§ 4, § 5e, § 5j, § 5l, § 5m)

- [ ] **Step 1: Checks, red.** § 5m ceilings: `CLAUDE.md` ≤ 6,500 bytes; the sum of core
  `load: always` rules ≤ `CLASS1_MAX`, set to today's sum rounded up to the next 100
  (`cat` the eight files, `wc -c`); `harness-maintenance.md` exists, is in the guides table with
  consumer "main session", and has the hooks table and the pack mechanics. `CLAUDE.md` still has
  the `.cjs`/`.mjs` sentence (§ 5j), the direct-dispatch and Prerequisites lines, and the line
  `A denial is **policy, not an error**`.
- [ ] **Step 2:** Run. Expected: FAIL on the ceiling and the new guide.
- [ ] **Step 3:** Move the loading-class explanation, Packs mechanics, the hooks table with its
  other notes, and Maintaining the harness. Shorten kept rows only where the row still tells a
  reader which file to open. Repoint every check and link that named the moved text.
- [ ] **Step 4: No lost instruction**, as Task 6 Step 5, for `CLAUDE.md`.
- [ ] **Step 5:** Whole check `ALL GREEN`; leak-check; commit `refactor(harness): CLAUDE.md is an index; maintenance detail moves to a guide`.

### Task 8: Acceptance (owner's go: it costs a review run)

- [ ] **Step 1:** Design Acceptance 4: one `/adversarial-review` replay on the past case the
  owner names (memory note `thoroughness-knobs-verification-refs`). Expected: every confirmed
  finding of the earlier run is found again. A missed one is reported, with the hunter's
  first-call context, before anything else continues.
- [ ] **Step 2:** `python3 -I scripts/dispatch-load.py --since <branch start>` → append to
  `baseline.md` as "after"; check each narrow agent against Acceptance 2.
- [ ] **Step 3:** Mark the design `implemented`; commit `docs(harness): role context acceptance`.
- [ ] **Step 4:** Whole-branch review, then the owner decides on the merge.

### Task 9: Roll-out (owner's go per project)

- [ ] Per project: `install.sh --update`; read the warnings; `install.sh --doctor`; where the
  helpers line prints and a helper needs a project rule, the owner edits
  `rules/project/guides-index.md`; `bash .claude/scripts/harness-check.sh`. Nothing is committed
  in a project without the owner's review.

### Outcome of Task 8

The replay (Step 1) missed findings: the narrowed hunters found 2, 1 and 1 distinct findings per
round, a full-loading control 5, and missed a major the control found (design § After the
acceptance replay). The owner chose that `adversarial-reviewer`, `review-judge`, `research-critic`
and `research-judge` load everything again and the helpers stay narrow (Task 8a): their
`omitClaudeMd` and map entries are gone, their files are back to their wording before Task 3,
`harness-check` holds them there, and the installer's warnings come from every role in the
installed map. Step 2's "after" table is in `baseline.md`.
