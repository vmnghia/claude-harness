# claude-code-harness

A drop-in harness for [Claude Code](https://claude.com/claude-code): two agent teams, the rules
they work by, and hooks that enforce the parts that matter. Built and used day to day on a
production web app, then made project-agnostic.

- **Feature workflow:** Planner → Coder → Tester → Reviewer, run step by step (`/planner`,
  `/coder`, `/tester`, `/reviewer`) or end to end (`/feature-flow`), with fix loops and iteration
  caps. For a bug, `/fix-bug` runs the same team from the diagnosis to a fix proven against its
  repro: red before the fix, green after. Agents never commit, push or create branches.
- **Readiness:** before a merge request, `/readiness` checks the final tree for code changed since
  the last review, changed lines the tests would not notice, and doc and comment lines that are no
  longer true. A fresh Coder fixes the last two (`--no-fix` skips it); unreviewed code stays open,
  with the review command to run. After an approved review, `/feature-flow` and `/fix-bug` run the
  same checks: the team's Coder fixes, and a review round covers the unreviewed code. Either way it
  writes a short note for the merge request.
- **Research team:** `/research` frames a question with you, then a lead dispatches a searcher,
  a web reader, an incident investigator (with a browser repro driver), a designer and a writer,
  and writes a findings file where every claim carries its provenance.
- **Cheap lookups:** the main session hands repo sweeps, docs lookups and searches of chat,
  tickets, wiki and other repos to three cheaper agents (`searcher` and `web-reader` on Haiku,
  `internal-reader` on Sonnet) instead of spending its own budget.
- **Research discipline:** label every claim (measured / read / inferred / assumed), pin every
  source's version, run a positive control before reporting "not found", stop at the third
  hypothesis.

## What's enforced, not just asked

| Hook | Stops |
|---|---|
| `git-guard.sh` | commits on and pushes to shared branches, plain `--force`, `--no-verify` |
| `quote-verify-gate.sh` | `web-reader` citing a quote that isn't a verbatim substring of the raw page (fabricated, garbled or paraphrased) |
| `sentry-read-gate.sh` | any Sentry MCP catalog operation that isn't read-only |
| `confluence-draft-gate.sh` | the research lead writing anything to Confluence but an unpublished draft |
| `lock-gate.sh` | while a measurement lock exists, it **asks** before another session runs a heavy command (builds, servers, installs, Lighthouse); the lock's owner and its own agents pass, so no idle session needs waking with a message |

`core/scripts/harness-check.sh` re-proves all of it: deny/allow matrices for each hook (with
positive controls), contract linters between agent files and the workflow rules, tool-boundary
checks, and dead links.

## Requirements

- Claude Code, `git`, `bash`, `node` ≥18, `sha256sum`. Claude Code ≥ 2.1.271 for the role-context
  saving: older versions ignore `omitClaudeMd`, so the narrow agents load every rule as before.
  Run the team flow and `/readiness` in auto mode (or approve writes as they come): on 2.1.346
  `acceptEdits` refuses their writes under `.claude/` as "sensitive files".
- Plugins the agents invoke: `superpowers` (brainstorming, plans, code-review reception) and
  `chrome-devtools-mcp` (Tester, repro driver, designer).
- Optional, used when your project has them: `atlassian` (Jira/Confluence), a Sentry MCP, a
  session-replay MCP. Mark each one yes/no in `project.md`; agents skip what you don't have.

## Install

```bash
git clone <this repo> ~/claude-code-harness
bash ~/claude-code-harness/install.sh /path/to/your-repo
```

This copies `core/` and the stack packs into `your-repo/.claude/` (refusing to overwrite any file
it didn't put there), merges the hook registrations into an existing `.claude/settings.json`, and
seeds `.claude/project.md`.

Then **fill in `.claude/project.md`**: owner, stack, commands, dev server, branches, code
layout, external systems, review checklist additions. It's the only file a project writes; the
harness never hardcodes those facts. A `TODO` left there reads as "not available": agents skip
that step and say so.

**Pick your stack packs.** Core is stack-neutral: it says what each role does and why. The how for
a stack lives in a pack, and a project keeps only the packs it names:

| Pack | For | Requires |
|---|---|---|
| `browser` | driving and testing a UI in a real browser | — |
| `node-ts` | Node and TypeScript conventions, the ESLint lint recipe | — |
| `react` | React components and hooks | `node-ts` |
| `nextjs` | Next.js apps | `browser`, `node-ts`, `react` |

With no `packs` selection (the template's `null`), install puts in every pack. Narrow the list
with the `"packs"` key in `.claude/project.md` (`null` = every pack, `[]` = core only; e.g.
`["node-ts"]` for a headless Node service), then run `install.sh --update`. An unknown pack, or a
pack without the packs it requires, is refused before anything changes. A surface no pack covers (an HTTP API, a queue) gets
a testing guide the project writes itself: see `.claude/guides/harness-maintenance.md` § Packs.

Check the install:

```bash
bash .claude/scripts/harness-check.sh      # expect: harness-check: ALL GREEN
```

A pack rule that matches no file in your repo (e.g. the react rules in a repo without `.tsx` or
`.jsx` files) prints a `SKIP` line naming the pack, not a failure: if that pack doesn't apply,
narrow `"packs"` and run `install.sh --update`.

Agent files load when a Claude Code session starts: start a new session after installing.

## Update and drift

```bash
bash ~/claude-code-harness/install.sh --update /path/to/your-repo
bash ~/claude-code-harness/install.sh --doctor /path/to/your-repo
```

`.claude/.harness-manifest` records the hash of every installed file and the installed packs.
`--update` replaces only files you haven't edited, in core and the selected packs; an edited file is
kept and the new version lands next to it as `<file>.harness-new` for you to merge. A file that left
core, or whose pack you deselected, is **retired** to `.claude/.harness-retired/<version>/` when
unedited (an edited one is kept, with a warning), so a moved rule stops loading. `--doctor` lists
edited, missing and outdated files, says `packs changed: run install.sh --update` when
`project.md`'s packs differ from the installed ones, and runs harness-check.

## Layout

```
core/                 installed to <repo>/.claude/
  CLAUDE.md           entry point: index of rules, guides, agents
  agents/ commands/   the two teams and their slash commands
  rules/              conventions. Claude Code loads every rule into every session and subagent
                      (an agent with `omitClaudeMd: true` gets only its hooks/role-context.json
                      files), so each declares a class: `load: always`, or `paths:` (loads once a
                      matching file is touched)
  guides/             task-specific contracts (research, feature workflow, review) and harness
                      maintenance, Read only by the agents, commands or sessions that need them
  hooks/              enforcement + session context; hooks/lib/project-config.cjs reads project.md
  templates/          spec, findings, capture sheet
  scripts/            harness-check, verify-quote, prune-session; review-tree (what a review covers);
                      prover and tree-delta (readiness); test-verdict (a suite with known failures);
                      settings-check (is every setting in project.md usable)
  skills/             bundled skills
  vendor/             js-yaml 4.1.0 (MIT), for the quote gate
packs/<name>/         stack packs (browser, node-ts, react, nextjs); each mirrors .claude/ and
                      installs there when project.md selects it; `requires` names the packs it needs
project-template/     project.md, seeded on install
install.sh            install / --update / --doctor
scripts/leak-check.sh this repo's pre-commit gate (see Contributing)
scripts/dispatch-load.py  maintainer tool: what each subagent loads at dispatch (T0 and its split)
docs/                 design history
```

## Contributing

This repo is public; the projects it came from are not. `scripts/leak-check.sh` runs as a
pre-commit hook (`git config core.hooksPath .githooks`) and blocks IPs, emails, token shapes,
home-directory paths, and every pattern in a **private denylist kept outside the repo**
(`~/.config/claude-code-harness/denylist`, one regex per line). Put your organisation's names
and domains there, so the repo never has to spell out what it forbids.

Run `bash core/scripts/harness-check.sh` after any change to `core/` or `packs/` (add
`HARNESS_CHECK_COMBOS=1` to also install and check every valid pack combination), and test a changed agent
or hook in a fresh `claude -p` session: a running session keeps the agent files it started with.

## License

MIT, see [LICENSE](./LICENSE). `core/vendor/js-yaml.min.cjs` is MIT, see
[core/vendor/js-yaml.LICENSE](./core/vendor/js-yaml.LICENSE).
