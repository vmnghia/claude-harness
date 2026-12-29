# CLAUDE.md — harness entry point

This file is the entry point of the Claude Code harness installed under `.claude/`. It indexes
the rules, guides and agents. **Project facts are not here:** read
[`project.md`](./project.md) first. It holds the stack, commands, dev server, branch flow,
external systems and owner. Anything this harness says about "the project's build command",
"the dev server" or "the owner" means what `project.md` says.

If `project.md` is missing or still has `TODO` values, say so instead of guessing them, and
skip the steps that need them.

## Rules

Classes: (1) `load: always`; (2) a guide, Read by its consumers; (3) `paths:` globs, loaded once
a matching file is touched. Project rules go in `rules/project/`. Why, packs, and adding a rule:
[harness-maintenance.md](./guides/harness-maintenance.md).

- [working-style.md](./rules/working-style.md) — (1) diffs, reviews, decision capture, where harness files live
- [autonomy.md](./rules/autonomy.md) — (1) what's OK without asking, what to ask the owner first (pushes, branches, any write to a shared system)
- [git.md](./rules/git.md) — (1) commit messages, branch names, pushing, diverged branches; the promotion flow is in `project.md`
- [delegation.md](./rules/delegation.md) — (1) **the main session hands lookups and commands to cheaper agents**: repo sweeps → `searcher`, web/docs lookups → `web-reader`, chat/tickets/wiki/other repos → `internal-reader`, long or repetitive commands → `runner`
- [research-discipline.md](./rules/research-discipline.md) — (1) provenance label on every claim, pin every source's version, positive control before any null, stop triggers, assumptions ledger
- [multi-session.md](./rules/multi-session.md) — (1) two or more Claude sessions on one machine: shared resources, the measurement lock, owning your processes
- [bug-fixes.md](./rules/bug-fixes.md) — (1) reproduce locally before fixing
- [plugin-skills.md](./rules/plugin-skills.md) — (1) when to use which plugin skill
- [verification.md](./rules/verification.md) — (3, code files) **type-check ≠ verified: exercise the running app, or the suite where that is the surface** before claiming done. Read it before verifying anything, even when no source file is open.
- Pack rules — under `rules/packs/<name>/`, each listed in its pack's index (class 1).
- [code-conventions.md](./rules/code-conventions.md) — (3, code files) generic helpers in generic files, a doc comment on exported helpers

## Guides

Loaded by the task that needs them, never auto-loaded. Each one names its consumers, which Read it before starting. The main session
reads it when the trigger applies.

| Guide | Consumers | Main session reads it when… |
|---|---|---|
| [research-workflow.md](./guides/research-workflow.md) | `/research`, research-lead, incident-investigator, repro-driver, searcher, designer, writer, research-critic, research-judge | running or resuming `/research`, or dispatching a research agent directly |
| [ai-workflow.md](./guides/ai-workflow.md) | `/feature-flow`, `/fix-bug` (§ Bug mode), `/planner` (§ Team protocol: the lead is the switchboard; peers message `main` only); coder, tester, reviewer, planner: only the § Team protocol and § Bug mode lines their files cite | running the team flow or dispatching one of its agents |
| [team-contract.md](./guides/team-contract.md) | coder, tester, reviewer, planner (injected at dispatch), `/planner`, `/feature-flow`, `/fix-bug` (the lead) | planning inline or leading the team flow: status blocks, message shapes, questions |
| [code-review.md](./guides/code-review.md) | reviewer | triaging review comments (CodeRabbit or human) |
| [adversarial-review.md](./guides/adversarial-review.md) | `/adversarial-review`, adversarial-reviewer, review-judge, research-critic, research-judge, coder (findings-only mode), reviewer (§ Finding discipline) | running `/adversarial-review`, or dispatching a hunter or the judge directly |
| [thoroughness.md](./guides/thoroughness.md) | `/adversarial-review`, `/feature-flow`, `/fix-bug`, `/research`, research-lead, adversarial-reviewer (§ Angles), research-critic (§ Angles) | parsing `--effort` / `--width` / `--dry` / `--max-agents`, or sizing a dispatch |
| [agent-skills.md](./guides/agent-skills.md) | — | answering "can you do X / is there a skill for X", or recommending skills |
| [readiness.md](./guides/readiness.md) | readiness, test-prover, fact-checker (injected at dispatch), `/readiness` | running `/readiness` or the flow's readiness step |
| [harness-maintenance.md](./guides/harness-maintenance.md) | main session | changing anything under `.claude/`, or explaining a hook denial |

Packs list their guides the same way, in their indexes, with a `Surface` column ([harness-maintenance.md](./guides/harness-maintenance.md) § Packs).

## Agents and commands

| Team | Agents (`agents/`) | Entry points (`commands/`) |
|---|---|---|
| Team flow | planner (standby), coder, tester, reviewer: persistent peers, questions through the lead, councils for decisions; the adversarial review as the gate | `/planner`, `/coder`, `/tester`, `/reviewer`, `/feature-flow`, `/fix-bug` |
| Adversarial review | adversarial-reviewer (×width per round, 2 by default), review-judge; coder in findings-only mode | `/adversarial-review` |
| Research team | research-lead, searcher, web-reader, incident-investigator, repro-driver, designer, writer, research-critic, research-judge (the critique) | `/research` |
| Readiness | readiness, test-prover, fact-checker: the final-tree checks before a merge request (also team-flow step 7) | `/readiness` |
| Delegation | runner, internal-reader | dispatched directly ([delegation.md](./rules/delegation.md)) |

`searcher`, `web-reader`, `internal-reader` and `runner` may be dispatched directly by the main session
([delegation.md](./rules/delegation.md)). No agent commits, pushes or creates branches.

**Prerequisites** (plugins the agents invoke): `superpowers` (brainstorming, writing-plans,
receiving-code-review), `chrome-devtools-mcp` (Tester, repro-driver, designer). Optional:
`atlassian` (Planner reads Jira/Confluence; research-lead writes Confluence drafts), a Sentry
MCP (incident-investigator). An agent whose system is marked `no` in `project.md` skips it.

## Hooks

The hooks and their notes: [harness-maintenance.md](./guides/harness-maintenance.md) § Hooks.
A denial is **policy, not an error**: don't retry, rephrase or work around it.

The harness's Node scripts are `.cjs`, so they stay CommonJS in a project
whose root `package.json` says `"type": "module"`; a new one is `.cjs` or `.mjs`, never bare `.js`.
**In such a project, hooks and scripts you add under `.claude/` must be `.cjs` or `.mjs` too:** a
`.js` there loads as an ES module, `require()` throws, and a hook fails without a word.
