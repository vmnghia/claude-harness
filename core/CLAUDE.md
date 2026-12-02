# CLAUDE.md — harness entry point

This file is the entry point of the Claude Code harness installed under `.claude/`. It indexes
the rules, agents and hooks. **Project facts are not here:** read
[`project.md`](./project.md) first. It holds the stack, commands, dev server, branch flow,
external systems and owner. Anything this harness says about "the project's build command",
"the dev server" or "the owner" means what `project.md` says.

If `project.md` is missing or still has `TODO` values, say so instead of guessing them, and
skip the steps that need them.

## Contents

- [Rules](#rules)
- [Guides](#guides)
- [Agents and commands](#agents-and-commands)
- [Hooks](#hooks)
- [Maintaining the harness](#maintaining-the-harness)

## Rules

Claude Code loads every `rules/**/*.md` at session start, recursively, into the main session **and
every subagent** (measured 2026-10-19). That's paid per session and per dispatch, so every rule
declares one of three **loading classes**. `harness-check` §5e fails an unmarked rule.

1. **Always loaded**, frontmatter `load: always`: safety and conduct rules a session might need
   without knowing it. When in doubt, a rule goes here.
2. **Loaded by the task**: lives in [guides/](./guides), which nothing auto-loads. Its consumers
   (commands, agents, skills) Read it explicitly. See [Guides](#guides).
3. **Loaded when code is touched**, frontmatter `paths:` (a list of globs): the platform loads the
   rule once a matching file is read or edited, in that session or subagent (measured 2026-10-21).

**Project-owned rules go in `rules/project/`, and project guides in `guides/project/`.** The
installer writes neither. Project guides are listed in `rules/project/guides-index.md`, which is
class 1, so every agent sees which ones its role reads.

- [working-style.md](./rules/working-style.md) — (1) diffs, reviews, decision capture, where harness files live
- [autonomy.md](./rules/autonomy.md) — (1) what's OK without asking, what to ask the owner first (pushes, branches, any write to a shared system)
- [git.md](./rules/git.md) — (1) commit messages, branch names, pushing, diverged branches; the promotion flow is in `project.md`
- [delegation.md](./rules/delegation.md) — (1) **the main session hands lookups and commands to Haiku**: broad repo sweeps → `searcher`, web/docs lookups → `web-reader`, long or repetitive commands (lint, builds, log sweeps, multi-step git) → `runner`, which runs only verbatim commands and lints report-only; cite only hook-verified `sources[]`
- [research-discipline.md](./rules/research-discipline.md) — (1) provenance label on every claim, pin every source's version, positive control before any null, stop triggers, assumptions ledger
- [multi-session.md](./rules/multi-session.md) — (1) two or more Claude sessions on one machine: shared resources, the measurement lock, owning your processes
- [bug-fixes.md](./rules/bug-fixes.md) — (1) reproduce locally before fixing
- [plugin-skills.md](./rules/plugin-skills.md) — (1) when to use which plugin skill
- [verification.md](./rules/verification.md) — (3, code files) **type-check ≠ verified: exercise the running app on its surface** before claiming done; fixtures that can break, tests, restart waits, measuring, object shape. Read it before verifying anything, even when no source file is open.
- Pack rules — under `rules/packs/<name>/`, each listed in its pack's index (`rules/packs/<name>/index.md`, class 1). For example, the browser pack's verification rule (3, web files) is how to verify in a real browser: the tool, device emulation, measurement pitfalls; the node-ts pack's conventions rule (3, TS/JS files) holds the Node and TypeScript code conventions.
- [code-conventions.md](./rules/code-conventions.md) — (3, code files) icons as components, generic helpers in generic files

When adding a convention, prefer extending an existing rule file. Add a new file only when the
topic doesn't fit, then index it here **with its class**.

## Guides

Loaded by the task that needs them, never auto-loaded. Each one names its consumers, which Read it before starting. The main session
reads it when the trigger applies.

| Guide | Consumers | Main session reads it when… |
|---|---|---|
| [research-workflow.md](./guides/research-workflow.md) | `/research`, research-lead, incident-investigator, repro-driver, searcher, designer, writer, research-critic, research-judge | running or resuming `/research`, or dispatching a research agent directly |
| [ai-workflow.md](./guides/ai-workflow.md) | `/feature-flow`, `/fix-bug` (§ Bug mode), `/planner`, planner, coder, tester, reviewer (§ Team protocol: the lead is the switchboard; peers message `main` only) | running the team flow or dispatching one of its agents |
| [code-review.md](./guides/code-review.md) | reviewer | triaging review comments (CodeRabbit or human) |
| [adversarial-review.md](./guides/adversarial-review.md) | `/adversarial-review`, adversarial-reviewer, review-judge, research-critic, research-judge, coder (findings-only mode), reviewer (§ Finding discipline) | running `/adversarial-review`, or dispatching a hunter or the judge directly |
| [thoroughness.md](./guides/thoroughness.md) | `/adversarial-review`, `/feature-flow`, `/fix-bug`, `/research`, research-lead, adversarial-reviewer (§ Angles), research-critic (§ Angles) | parsing `--effort` / `--width` / `--dry` / `--max-agents`, or sizing a dispatch |
| [agent-skills.md](./guides/agent-skills.md) | — | answering "can you do X / is there a skill for X", or recommending skills |

Packs list their guides the same way, each in its `rules/packs/<name>/index.md` (class 1), with a
`Surface` column. A guide with a surface is a **testing guide**: how to drive a scenario on that
surface (`browser`, or a name the project chooses, such as `http`). Tester, repro-driver,
incident-investigator and planner find a scenario's testing guide by its `surface:` line (absent:
`browser`). A project that writes its own testing guide adds a `Surface` column to
`rules/project/guides-index.md` and fills it for that row; a row with no surface is an ordinary
guide, so an index without the column stays valid.

## Agents and commands

| Team | Agents (`agents/`) | Entry points (`commands/`) |
|---|---|---|
| Team flow | planner (standby), coder, tester, reviewer: persistent peers, questions through the lead, councils for decisions; the adversarial review as the gate | `/planner`, `/coder`, `/tester`, `/reviewer`, `/feature-flow`, `/fix-bug` |
| Adversarial review | adversarial-reviewer (×width per round, 2 by default), review-judge; coder in findings-only mode | `/adversarial-review` |
| Research team | research-lead, searcher, web-reader, incident-investigator, repro-driver, designer, writer, research-critic, research-judge (the critique) | `/research` |
| Delegation | runner | dispatched directly ([delegation.md](./rules/delegation.md)) |

`searcher`, `web-reader` and `runner` may be dispatched directly by the main session
([delegation.md](./rules/delegation.md)). No agent commits, pushes or creates branches.

**Prerequisites** (plugins the agents invoke): `superpowers` (brainstorming, writing-plans,
receiving-code-review), `chrome-devtools-mcp` (Tester, repro-driver, designer). Optional:
`atlassian` (Planner reads Jira/Confluence; research-lead writes Confluence drafts), a Sentry
MCP (incident-investigator). An agent whose system is marked `no` in `project.md` skips it.

## Hooks

Registered in [settings.json](./settings.json) unless noted. A denial is **policy, not an error**:
don't retry, rephrase or work around it.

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
`project.md` is absent. They need `node` ≥18 on `PATH`. The harness's Node scripts are `.cjs`, so they stay CommonJS in a project
whose root `package.json` says `"type": "module"`; a new one is `.cjs` or `.mjs`, never bare `.js`.
**In such a project, hooks and scripts you add under `.claude/` must be `.cjs` or `.mjs` too:** a
`.js` there loads as an ES module, `require()` throws, and a hook fails without a word (that is
how git-guard and lock-gate fell back to defaults, 2026-11-05). The installer lists them,
`session-context` reports `esm_js=`, harness-check §5j fails on them; elsewhere, a project's `.js`
is its own business. The quote gate parses YAML with the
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
- Templates: [spec-template.md](./templates/spec-template.md) (Planner),
  [findings-template.md](./templates/findings-template.md) (research runs, copied to
  `.claude/investigations/YYYY-MM-DD-<slug>/findings.md`).
