# Harness maintenance — loading classes, packs, hooks

Consumer: **the main session**, when it changes anything under `.claude/` (a rule, guide, agent,
command, hook or pack selection) or explains a hook denial. Nothing auto-loads this file:
[`CLAUDE.md`](../CLAUDE.md) indexes it, and keeps what every session needs.

## Loading classes

Claude Code loads every `rules/**/*.md` at session start, recursively, into the main session **and
every subagent** (measured 2026-10-19). That's paid per session and per dispatch, so every rule
declares one of three **loading classes**. `harness-check` §5e fails an unmarked rule.

1. **Always loaded**, frontmatter `load: always`: safety and conduct rules a session might need
   without knowing it. When in doubt, a rule goes here.
2. **Loaded by the task**: lives in [guides/](../guides), which nothing auto-loads. Its consumers
   (commands, agents, skills) Read it explicitly. See [`CLAUDE.md` § Guides](../CLAUDE.md#guides).
3. **Loaded when code is touched**, frontmatter `paths:` (a list of globs): the platform loads the
   rule once a matching file is read or edited, in that session or subagent (measured 2026-10-21).

**Project-owned rules go in `rules/project/`, and project guides in `guides/project/`.** The
installer writes neither. Project guides are listed in `rules/project/guides-index.md`, which is
class 1, so every agent sees which ones its role reads.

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
  guide, so an index without the column stays valid.
- **harness-check** runs a pack's checks when the pack is installed, and otherwise prints
  `SKIP <check> (pack <name> not installed)`. An installed pack rule whose `paths:` match no file
  in the repo prints `SKIP … (pack <name> may not apply here: narrow "packs" …)`, not a failure.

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
| `review-bash-gate.sh` | PreToolUse(Bash) | for calls whose `agent_type` is `adversarial-reviewer`, `review-judge`, `research-critic` or `research-judge` only: allows read-only git and throwaway scripts under the session scratchpad, denies the rest, fails closed; the two research types also get `git grep` and `verify-quote.sh`; every other caller passes |

Hooks read project facts through `hooks/lib/project-config.cjs` and fall back to defaults when
`project.md` is absent. They need `node` ≥18 on `PATH`. In a project whose root `package.json`
says `"type": "module"`, a `.js` hook under `.claude/` fails without a word: that is how git-guard
and lock-gate fell back to defaults, 2026-11-05 ([`CLAUDE.md` § Hooks](../CLAUDE.md#hooks) has
the rule). The installer lists such files, `session-context` reports `esm_js=`, harness-check §5j
fails on them; elsewhere, a project's `.js` is its own business. The quote gate parses YAML with the
vendored `vendor/js-yaml.min.cjs` (v4.1.0, MIT).

**Agent files load at session start.** An edit to `agents/*.md`, its frontmatter hooks included,
reaches only sessions started afterwards. Test agent and hook changes in a fresh `claude -p`.

## Maintaining the harness

- `bash .claude/scripts/harness-check.sh` — self-check: hook integrity and deny/allow matrices,
  contract linters, tool boundaries, quote-verification matrices. Run after any change under
  `.claude/`. Exit 0 = all green.
- `bash .claude/scripts/verify-quote.sh <url> "<quote>"` — is a quote a verbatim substring of
  the page? `MATCH` / `NO MATCH` / `UNCHECKABLE`.
- `python3 .claude/scripts/prune-session.py` — truncate a transcript too large to `--resume`.
- Templates: [spec-template.md](../templates/spec-template.md) (Planner),
  [findings-template.md](../templates/findings-template.md) (research runs, copied to
  `.claude/investigations/YYYY-MM-DD-<slug>/findings.md`).
