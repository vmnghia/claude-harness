# Harness maintenance — loading classes, packs, hooks

Consumer: **the main session**, when it changes anything under `.claude/` (a rule, guide, agent,
command, hook or pack selection) or explains a hook denial. Nothing auto-loads this file:
[`CLAUDE.md`](../CLAUDE.md) indexes it, and keeps what every session needs.

## Loading classes

Claude Code loads every `rules/**/*.md` at session start, recursively, into the main session **and
every subagent** (measured 2026-10-19), except an agent with `omitClaudeMd: true`: it gets only what
`hooks/role-context.json` lists for it ([§ Role context](#role-context)). That's paid per session and
per dispatch, so every rule declares one of three **loading classes**. `harness-check` §5e fails an unmarked rule.

1. **Always loaded**, frontmatter `load: always`: safety and conduct rules a session might need
   without knowing it. When in doubt, a rule goes here.
2. **Loaded by the task**: lives in [guides/](../guides), which nothing auto-loads. Its consumers
   (commands, agents, skills) Read it explicitly. See [`CLAUDE.md` § Guides](../CLAUDE.md#guides).
3. **Loaded when code is touched**, frontmatter `paths:` (a list of globs): the platform loads the
   rule once a matching file is read or edited, in that session or subagent (measured 2026-10-21).

**Project-owned rules go in `rules/project/`, and project guides in `guides/project/`.** The
installer writes neither. Project guides are listed in `rules/project/guides-index.md`, which is
class 1 and injected into every narrow role, so every agent sees which ones its role reads.

When adding a convention, prefer extending an existing rule file. Add a new file only when the
topic doesn't fit, then index it in [`CLAUDE.md` § Rules](../CLAUDE.md#rules) **with its class**.

## Packs

Core is stack-neutral: it says **what** each role does and **why**. A **pack** says **how** for
one stack, and a project installs only the packs it selects.

| Pack | What it adds (moved out of core) | Requires |
|---|---|---|
| `browser` | the testing guide, Surface `browser` (driving a scenario, from tester, repro-driver, planner, incident-investigator and `bug-fixes.md`); the verification rule, class 3, web files (the chrome-devtools MCP, pristine SSR HTML, devices, measuring, from `verification.md`, `research-discipline.md` §3, `multi-session.md` and `plugin-skills.md`) | — |
| `node-ts` | the conventions rule, class 3, TS/JS files (import aliases, JSDoc, `as any` and `tsc`, `node_modules` and `nodemon`, from `code-conventions.md`, `multi-session.md`, coder, reviewer, searcher); the lint guide for runner (the ESLint recipe, from `delegation.md` and runner) and `scripts/eslint-summary.cjs` | — |
| `react` | the conventions rule (icons as components, from `code-conventions.md`) and the verification rule (the hydration probe, duplicate keys, UA-gated hooks, from `verification.md`), both class 3, TSX/JSX files; the review guide for reviewer (React items, from reviewer) | `node-ts` |
| `nextjs` | the nextjs rule, class 3, TS/JS files and `next.config.*` (the shared build output, no programmatic routing in a user flow, SSR, from `bug-fixes.md`, `verification.md`, `multi-session.md` and reviewer); the versioned Next.js docs URL in its index (from `research-discipline.md` §2) | `browser`, `node-ts`, `react` |

- **Selecting.** The `"packs"` key of the `json harness` block in [`project.md`](../project.md):
  absent or `null` = every pack, `[]` = core only, otherwise a list of pack names. Change it, then
  run `install.sh --update`: a selected pack's files are installed, and a deselected pack's
  unedited files are retired to `.harness-retired/<version>/` (an edited one is kept, with a
  warning). `install.sh` refuses an unknown name or a missing requirement before changing
  anything. The manifest's `packs` line records what is installed; `install.sh --doctor` prints
  `packs: installed <list> · project.md <list>`, and `packs changed: run install.sh --update`
  when the two differ.
- **Where pack files land.** A pack mirrors `.claude/`: its rules under `rules/packs/<name>/`, its
  guides under `guides/packs/<name>/` (`eslint-summary.cjs` keeps `scripts/`, the path lint
  recipes name). They are updated like core files. No core file names a pack file by path: core
  reaches pack content through the rules' own loading (a pack rule loads like a core rule, by its
  class) and the pack indexes.
- **The pack index**, `rules/packs/<name>/index.md`, class 1: a table `Guide | Consumers | Surface |
  Main session reads it when…` of the pack's guides, then the pack's rules with their classes. A
  role named in Consumers reads that guide: runner and reviewer read every guide their packs'
  indexes list for them, and a testing guide is found by its surface.
- **Surfaces.** A guide with a surface is a **testing guide**: how to drive a scenario on that
  surface (`browser`, or a name the project chooses, such as `http`). Tester, repro-driver,
  incident-investigator and planner find a scenario's testing guide by its `surface:` line
  (absent: `browser`). When there is none, tester reports the scenario `not_run` and repro-driver
  returns `BLOCKED`, each with `no testing guide for <surface>`; planner lists it under Open
  Questions. A project that writes its own testing guide adds a `Surface` column to
  `rules/project/guides-index.md` and fills it for that row; a row with no surface is an ordinary
  guide. A testing guide's row may also have a `Red run` column, which says how `/fix-bug` sees a bug
  red there: `drive` (or an empty cell), Tester drives the unfixed app; `test`, a failing test shows
  it, which Coder writes first ([ai-workflow.md](./ai-workflow.md) § The red test). Any other value stops
  the run, with a message that names the row. A guide with `test` says
  how to run one test and how to read its result. For a bug on a surface with no testing guide it
  stands for that surface (`stands for: <surface>` in the spec), so it also says which code it
  covers when there are several. Both columns are optional: an index without either
  column stays valid.
- **harness-check** runs a pack's checks when the pack is installed, and otherwise prints
  `SKIP <check> (pack <name> not installed)`. An installed pack rule whose `paths:` match no file
  in the repo prints `SKIP … (pack <name> may not apply here: narrow "packs" …)`, not a failure.
- **No .NET pack, by decision (2026-12-22).** One project uses it so far. When a second .NET project
  adopts the harness, compare the two projects' own rules, guides and checklist additions: what both
  need is the pack.

## Hooks

Registered in [settings.json](../settings.json) unless noted.

| Hook | Event | What it does |
|---|---|---|
| `git-guard.sh` | PreToolUse(Bash) | denies commits on and pushes from/to shared branches (`project.md` `shared_branches`), plain `--force`, `--no-verify` |
| `sentry-read-gate.sh` | PreToolUse(Sentry `execute_sentry_tool`) | allows only read-only Sentry catalog operations; fails closed |
| `lock-gate.sh` | PreToolUse(Bash) | while a measurement lock exists, **asks** before another session's heavy command (`project.md` `heavy_commands`); the owner (same `session_id`) and its subagents pass; fails open |
| `session-context.sh` | SessionStart | prints branch, dirty files, newest spec+plan, test-runner presence, harness drift, project `.js` under `.claude/` that loads as an ES module (`esm_js=`), this session's `session=` id, and any active lock |
| `confluence-draft-gate.sh` | PreToolUse, **in `research-lead.md`'s frontmatter** | research-lead may write Confluence drafts only |
| `quote-verify-gate.sh` | Stop and PreToolUse(`SubagentHandback`), **in `web-reader.md`'s frontmatter** | every quote web-reader cites must be a verbatim substring of its page, checked before the report reaches the caller; every pass is logged |
| `role-context.sh` | SubagentStart, chunks 1-4 | injects the dispatched role's files from `hooks/role-context.json` ([§ Role context](#role-context)); an unmapped agent gets nothing; never blocks a dispatch |
| `review-bash-gate.sh` | PreToolUse(Bash) | for calls whose `agent_type` is `adversarial-reviewer`, `review-judge`, `research-critic`, `research-judge` or `fact-checker` only: allows read-only git and throwaway scripts under the session scratchpad, denies the rest, fails closed; the two research types also get `git grep` and `verify-quote.sh`; `fact-checker` gets read-only git only: in this repo the list above plus `git grep` and `git ls-tree`, in a `related_repos` path or a folder under one (never the project root) only `show`, `log`, `ls-tree`, `rev-parse`, `merge-base` and `git grep <pattern> origin/<branch> --` (`--` right after the ref, no backslash), every revision there `origin/<branch>` of a branch configured for that path (a hash only for `merge-base --is-ancestor <hash> origin/<branch>`, `show <hash>`, `log -1 <hash>`; its denials cite `agents/fact-checker.md` § Boundaries); every other caller passes |

Hooks read project facts through `hooks/lib/project-config.cjs` and fall back to defaults when
`project.md` is absent. They need `node` ≥18 on `PATH`. In a project whose root `package.json`
says `"type": "module"`, a `.js` hook under `.claude/` fails without a word: that is how git-guard
and lock-gate fell back to defaults, 2026-11-05 ([`CLAUDE.md` § Hooks](../CLAUDE.md#hooks) has
the rule). The installer lists such files, `session-context` reports `esm_js=`, harness-check §5j
fails on them; elsewhere, a project's `.js` is its own business. The quote gate parses YAML with the
vendored `vendor/js-yaml.min.cjs` (v4.1.0, MIT).

**Agent files load at session start.** An edit to `agents/*.md`, its frontmatter hooks included,
reaches only sessions started afterwards. Test agent and hook changes in a fresh `claude -p`.

## Role context

Agents with `omitClaudeMd: true` in their frontmatter (Claude Code ≥ 2.1.271) load no `CLAUDE.md`
and no `rules/`. `hooks/role-context.sh`, registered as four SubagentStart hooks, injects what
[`hooks/role-context.json`](../hooks/role-context.json) lists for the dispatched agent instead. The
team peers get `guides/team-contract.md` the same way and `readiness`, `test-prover` and
`fact-checker` get `guides/readiness.md`; none of them sets `omitClaudeMd`, so the file comes on
top of `CLAUDE.md` and the rules.

The narrow agents are `web-reader`, `searcher`, `writer`, `runner` and `internal-reader`. The review and research
agents (`adversarial-reviewer`, `review-judge`, `research-critic`, `research-judge`) deliberately
load everything: narrowed, they found fewer defects in a replay of a past review and could not see
the rules of the user's own `CLAUDE.md`. Their dispatch saving was about a tenth of what a thorough
hunter spends, so it did not pay for the lost findings.

- **The map**: `{ "<agent>": [<entry>, …] }`. An entry is a path relative to `.claude/` with at most
  one `*`, or one of two words: `project-always` (every `rules/project/*.md` with `load: always`,
  `guides-index.md` first) and `root-claude-md` (the repo's own `CLAUDE.md`). An entry with a `..`
  segment or an absolute path is skipped. An agent not in the map gets nothing. No shipped entry
  uses either word now; they stay for a future narrow role.
- **Chunks**: whole files, in list order, first-fit into four chunks of at most 9,000 UTF-8 bytes,
  header included. A file is never cut.
- **Fallback lines**: chunk 1 ends with `Read <path> before you start.` for each file that fits no
  chunk and each existing `@<path>` import target of an injected file; a role without Read gets one
  `Role context missing: …` line instead. For a dispatch the hook never reached, each mapped agent
  file says to Read any file named in that paragraph whose `=== <path> ===` line is absent
  (web-reader: report `role_context: missing`, which the research lead's routing table in
  `guides/research-workflow.md` acts on).
- **Log**: `.claude/logs/role-context.log` (an unreadable map, a skipped entry, any other error).
  `node .claude/hooks/lib/role-context.cjs --plan <agent>` shows where each file lands; install,
  `--update` and `--doctor` warn about a file too large to inject.
- **Making an agent narrow**: for an agent that judges work, first replay a past review with it
  narrowed and with full loading, and narrow it only if it finds as much. Add `omitClaudeMd: true`
  to its frontmatter and a map entry (harness-check fails a narrow agent without one), then audit
  every sentence of the `load: always` rules the role acts on: each one is injected, written into
  the agent file, or enforced by a hook. List `rules/packs/*/index.md` in the entry: pack indexes
  are `load: always`, so a narrow role without them loses their pins (the versioned docs URLs) and
  the rules they list. Give the agent file the fallback clause.

## Maintaining the harness

- `bash .claude/scripts/harness-check.sh` — self-check: hook integrity and deny/allow matrices,
  contract linters, tool boundaries, quote-verification matrices. Run after any change under
  `.claude/`. Exit 0 = all green.
- `node .claude/scripts/settings-check.cjs` — is every setting of `project.md` one the harness can use,
  and every `Red run` value one it knows? Seconds. `FAIL`: a value nothing can use, or a key one slip away
  from a real one (a reader falls back to its default without a word). `WARN`: legal, probably not meant.
  `install.sh` prints it on install, `--update` and `--doctor`; harness-check § 3 counts its FAIL lines.
  **A new key in `project.md` gets a row in its `RULES`**, or every project that uses it is warned.
- Permission mode: on Claude Code 2.1.346 `acceptEdits` refuses writes under `.claude/`
  ("sensitive file"), so the team flow and `/readiness`, which write specs, runs and readiness
  files there, need auto mode or a mode that lets you approve those writes.
- `bash .claude/scripts/verify-quote.sh <url> "<quote>"` — is a quote a verbatim substring of
  the page? `MATCH` / `NO MATCH` / `UNCHECKABLE`.
- `python3 .claude/scripts/prune-session.py` — truncate a transcript too large to `--resume`.
- Templates: [spec-template.md](../templates/spec-template.md) (Planner),
  [findings-template.md](../templates/findings-template.md) (research runs, copied to
  `.claude/investigations/YYYY-MM-DD-<slug>/findings.md`).
