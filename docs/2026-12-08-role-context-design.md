# Role context: each agent loads what its role needs

Status: approved by the owner 2026-12-08 (builder check done); implemented on `feat/role-context`, with the
review and research agents returned to full loading after the acceptance replay
(§ After the acceptance replay). Paths start with `core/`,
`packs/`, `docs/`, `scripts/` or `install.sh`; an installed project sees `core/` as `.claude/`.

## Intent

A subagent pays for the whole harness before it does any work, and the one thing it is asked to
load for itself, its guide, it mostly skips. The owner wants both fixed, biggest saving first:
an agent gets the rules its role acts on, put in front of it, and nothing else.

## Evidence

Measured 2026-12-08 from about 320 subagent transcripts (Claude Code 2.1.312–2.1.339) and five
probe runs. Method and numbers: memory note `subagent-dispatch-load-measured`; the scripts are in
`docs/2026-12-08-role-context-evidence/` (session copies, with a hardcoded repo path).

- **Every dispatch starts at 38–72k input tokens.** 30–35k of it is the same for every agent in a
  project: core class-1 rules ≈16k, the harness `CLAUDE.md` 4–5k, pack and project rules 1–12k,
  the user's and repo's `CLAUDE.md` and the memory index 2–14k.
- **None of it is reused.** First calls read ≈3% from cache: the rules share a cache segment with
  the dispatch prompt, so every dispatch writes them again.
- **The narrow agents are the most dispatched and need the least.** `adversarial-reviewer` 95
  runs, `research-critic` 48, `web-reader` 29, `runner` 11, `searcher` 11. Their files name two
  things from the always-loaded set: `rules/research-discipline.md` (6.8k characters) and the
  indexes that route a role to its guides (`rules/project/guides-index.md`,
  `rules/packs/<name>/index.md`).
- **A guide the agent is told to Read is skipped when the agent's own file looks complete.** In
  runs that did real team work, `guides/ai-workflow.md` was opened by coder in 3 of 6, reviewer
  1 of 5, tester 0 of 6. Peers dispatched on standby and resumed later did the work in the same
  transcript without opening it. Status blocks were still right, because each agent file repeats
  its own. Policies that live only in the guide (iteration, unit tests, branch) were not checked.
  Guides that are an agent's core procedure are read: hunters 89 of 95, reviewers
  `adversarial-review.md` 5 of 5, research-lead 8 of 8.
- **Probes** (throwaway project, Haiku, a control agent beside each):
  1. `omitClaudeMd: true` in an agent's frontmatter drops the user, repo and harness `CLAUDE.md`,
     every `load: always` rule and the memory index. Path-scoped rules still load on a matching
     Read. Needs Claude Code ≥ 2.1.271.
  2. A `SubagentStart` hook registered in `settings.json` receives `agent_type` and can put text
     into the subagent's context with `hookSpecificOutput.additionalContext`. It works under
     `omitClaudeMd`.
  3. That text is capped per hook entry: 9,500 characters arrived whole; 12,000 and more were
     replaced by a 2 KB preview and a file path. Three entries of 9,000 characters each, under
     one `SubagentStart` group, all arrived whole, in no fixed order.
  4. `skills:` in an agent's frontmatter preloads the full skill body under `omitClaudeMd`,
     without the Skill tool and without the skill listing.

## Decisions (owner, 2026-12-08)

1. Per-role loading for the narrow agents, then the `CLAUDE.md` slimming. Not "trim in place"
   (moving rules to guides): guides get skipped. Not rules-as-skills: highest risk.
2. Biggest savings first.
3. The guide-reading gap is in scope.
4. The review and research agents keep the project's own always-loaded rules **and the repo's
   root `CLAUDE.md`**.
5. Installing or updating the harness warns when the root `CLAUDE.md` is over 9,000 characters,
   the most a hook entry can inject (as built: over its room, about 8,885 UTF-8 bytes).

Decisions 4 and 5 were written for the review and research agents. Since the acceptance replay
those agents load everything, so both now apply to any future narrow role that maps
`project-always` or `root-claude-md`.

## Goals

- A narrow agent's first call carries its own file, its tools, its brief and the rule text its
  role acts on: about 10–15k tokens where it is 38–43k today, plus, for the review and research
  agents, the project's own always-loaded rules and root `CLAUDE.md`.
- What a role must know arrives without the role choosing to read it.
- One home per fact: no rule text is copied into agent files.
- The saving cannot erode unnoticed: `harness-check` holds a budget.

## Non-goals

- Changing what the main session loads, beyond the smaller `CLAUDE.md`.
- Moving `multi-session.md` or `delegation.md` out of class 1.
- Keeping read-only agents from loading path-scoped rules (12–19k; they are scoped by path, not
  role, and need their own design).
- Coder's skill listing (≈11k), splitting `guides/adversarial-review.md`, an audit step in
  `find-skills`. Follow-ups, in that order of saving.
- A per-project role map. Projects route roles through `rules/project/guides-index.md`, which
  every mapped role receives.

## Anti-goals

- An agent that silently has no rules. If injection fails, the agent is told which files to Read.
- A truncated rule. A file goes in whole or is named for reading.
- Weaker enforcement. Hooks (`git-guard`, `review-bash-gate`, `lock-gate`, the quote gate) do not
  depend on anything this design removes, and stay as they are.

## Approaches

| | What | Trade-off |
|---|---|---|
| **1. Per-role loading (chosen)** | Narrow agents omit the shared instructions; a hook injects the files their role needs | New hook; no injected file over its room (about 8.9k bytes) |
| 2. Trim in place | Move situational rules to guides, slim `CLAUDE.md` | ≈12k saved for everyone, but the moved rules become opt-in reads |
| 3. Rules as preloaded skills | `skills:` per agent | One source, no cap, but project-owned indexes cannot be skills and the main session would depend on description-triggering |

Within approach 1, the injection mechanism is the `SubagentStart` hook, not copies in agent
files (two homes) and not `skills:` (cannot carry project files). `skills:` stays the verified
fallback for a role whose needs outgrow the cap.

## Design

### 1. `hooks/role-context.sh` and its map

- Registered in `core/settings.json` under `SubagentStart` **four times**, as chunks 1 to 4
  (`role-context.sh 1` …). Three entries were probed; the builder confirms four arrive whole
  before relying on the fourth. Node ≥18 like the other hooks; the logic in a `.cjs` beside it if the
  builder prefers.
- `hooks/role-context.json` maps an agent name to an ordered list of entries. An entry is a path
  relative to `.claude/`, with at most one `*`, or one of two words: `project-always`, every
  `rules/project/*.md` whose frontmatter is `load: always`, the index first; `root-claude-md`,
  the `CLAUDE.md` at the repo root (not the harness's own `.claude/CLAUDE.md`, and not the
  user's global one). A missing file is skipped.
- The hook packs the role's files, in list order, into chunks of at most **9,000 UTF-8 bytes**,
  header included; a file is never split. A file's room, the most its text can be and still fit
  an empty chunk, is about 8,860–8,885 bytes, by the length of its path (`role-context.cjs --room`). Entry *n* emits chunk *n* as `additionalContext`: one line saying these
  files are already in context and need not be read, then each file under a line
  `=== <path> ===`, frontmatter stripped. Chunks arrive in no fixed order, so each stands alone.
- A file that fits no chunk (over its room, or a fifth chunk) is not injected. Chunk 1
  ends with one line per such file: `Read <path> before you start.` A core file in that state
  fails `harness-check`; only a project file can reach it at run time.
- An agent with no entry gets nothing (built-in and plugin agents, and every agent this design
  does not list).
- On any error the hook exits 0, logs to `.claude/logs/role-context.log`, and chunk 1 emits one
  `Read <path> before you start.` line per mapped file, or nothing if the map cannot be read.
- **A role without the Read tool** (`web-reader`) cannot follow that line. For it the line reads
  `Role context missing: <paths>. Put "role_context: missing" in your report.`, so the
  dispatcher sees it. Its project guides keep arriving in the brief, as today.

### 2. Narrow agents

`omitClaudeMd: true` in the frontmatter of each, and a map entry. As built, after the acceptance
replay, only the four helpers are narrow:

| Agent | Injected |
|---|---|
| `web-reader`, `searcher`, `writer` | `rules/research-discipline.md`, `rules/packs/*/index.md`, `rules/project/guides-index.md` (pack indexes added after the final review) |
| `runner` | `rules/packs/*/index.md`, `rules/project/guides-index.md` |

The helpers fetch, search, write copy and run commands: they get the indexes only (the project's and the packs').
The design narrowed `adversarial-reviewer`, `review-judge`, `research-critic` and `research-judge`
too, with `rules/research-discipline.md`, the pack indexes, `project-always` and `root-claude-md`:
they judge a project's code and claims, so they were to keep the project's own always-loaded rules
and its root `CLAUDE.md` (decision 4). The replay showed they find less that way; they load
everything again, and the rest of this section describes the design as approved.

**The size warning (decision 5).** `install.sh` (install and `--update`) and `install.sh --doctor`
print a warning, and change nothing, when:

- the root `CLAUDE.md` is over 9,000 characters: `root CLAUDE.md is <n> characters, over the
  9,000 a hook can inject: review agents are told to Read it instead. Split it, or move sections
  into rules/project/.`;
- a `load: always` file under `rules/project/` is over 9,000 characters (the same sentence, for
  that file);
- the files of the review role need more than four chunks: the files left out are named.

As built, the warnings come from every role in the installed map and name the roles instead of
"review agents"; the limit is the file's room (§ After the acceptance replay).

All four review and research agents have the Read tool, so the fallback line reaches them.

- Each agent file loses its "Read `rules/research-discipline.md`" and "Read … `guides-index.md`"
  instructions and says instead that both are in its context. Instructions to Read a *guide*
  the index lists stay. `web-reader` has no Read tool and already says so: only its wording
  about the discipline rule changes.
- **Audit before the switch**, one table per agent in the plan: every sentence of the class-1
  rules that the role acts on is either already in its file, in an injected file, or enforced by
  a hook. A sentence that is none of these is moved into the agent file. Expected to matter for
  `runner` (`multi-session.md` §2b, own your processes) and for nothing else.
- What these agents stop seeing, on purpose: the user's global `CLAUDE.md`, the harness
  `CLAUDE.md`, the memory index, the other core class-1 rules, and (the helpers only) the repo's
  `CLAUDE.md` and class-1 project rules other than the index.
- A project index may say which rules are "always loaded, so not listed". That stays true for
  the review and research agents and stops being true for the helpers. The index is
  project-owned: `install.sh --doctor` prints which roles no longer receive class-1 project
  rules, and the owner edits the index at roll-out where a helper needs one.
- On Claude Code older than 2.1.271 the key is ignored: the agent loads everything plus the
  injected copy. Safe, and `install.sh --doctor` prints a line saying the saving is inactive.

### 3. Team peers and their contract

Coder, tester, reviewer and planner keep the shared instructions. Their gap is the guide.

- New `guides/team-contract.md`: what a peer acts on in `ai-workflow.md`, **moved**, not
  copied. Certain members (6.8k characters today): Status block contract, Unit tests policy, and
  from Team protocol the Message shapes and Questions subsections. A further section moves only
  if a peer, not the lead, acts on it (candidates: Iteration policy, Branch policy, Blockers and
  decisions). Tool boundaries and What ends the flow stay: the first is enforced by frontmatter,
  the second is the lead's. Ceiling **8,500 characters**, so that it fits the hook's budget whole
  with its header.
- `ai-workflow.md` keeps the lead's material (roster and run document, the switchboard, the
  procedure, bug mode) and links to the contract. Its consumers table changes to match.
- The map injects `guides/team-contract.md` for the four peers. Their files drop "Read
  `ai-workflow.md` for the shared contract" and keep their own payload block, which the contract
  does not repeat.
- The planner also runs **inline** in the main session (`/planner`, and `/feature-flow` without
  `--auto`), where no `SubagentStart` fires. `commands/planner.md` and the inline path of
  `commands/feature-flow.md` Read `guides/team-contract.md` themselves.
- Cost: about 3k tokens per peer dispatch, guaranteed, in place of a read that happened in 4
  of 17 working runs.

### 4. `CLAUDE.md` becomes an index

- Stays: the `project.md` pointer, the rules list with classes, the guides table, the agents and
  commands table with its direct-dispatch and Prerequisites lines, the sentence that a project's
  hooks and scripts under `.claude/` must be `.cjs` or `.mjs` in an ESM host (`harness-check`
  already requires it there), and one line: a hook denial is policy, not an error; don't retry,
  rephrase or work around it.
- Moves to a new `guides/harness-maintenance.md` (consumer: the main session, when changing
  anything under `.claude/` or explaining a denial): the loading-class explanation, pack
  mechanics, the hooks table and its other notes, Maintaining the harness. Detail inside a kept
  row may move there too, when the row keeps what the reader needs to choose the file.
- Ceiling: **6,500 characters**, from 14,400. Saves about 3k tokens in the main session and in
  every agent that still loads it.

### 5. `harness-check`

- Role context: every agent with `omitClaudeMd: true` has a map entry and the reverse for the
  narrow set; every literal map path exists in core or is project-owned; no core file in the
  map exceeds its room; for each mapped role, on a fixture, every chunk is valid JSON
  within 9,000 bytes and the chunks together carry each file's first heading exactly once;
  an oversized project file yields its `Read` line; an unmapped `agent_type` yields nothing; an
  unreadable map yields exit 0; `settings.json` registers the four entries.
- The installer's size warning: fixtures with a root `CLAUDE.md` at its room and one byte over,
  an oversized `load: always` project rule, and a review role that needs five chunks.
- No agent file tells its role to Read a file its map entry injects.
- Ceilings: `CLAUDE.md` 6,500 characters; `guides/team-contract.md` 8,500; the sum of core
  `load: always` rules, set to its value when this work lands, so growth needs an edited number.

### 6. `scripts/dispatch-load.py`

`docs/2026-12-08-role-context-evidence/dispatch-load.py` cleaned up (no hardcoded path),
standard library only, in the repo's `scripts/` (a maintainer tool, not installed into
projects): per agent type, the median first-call input
tokens from local transcripts since a date, and the split by part.

## Order of work

1. `dispatch-load.py`, with today's numbers recorded as the baseline.
2. The hook, its map and its `harness-check` section, with no agent switched.
3. Narrow agents, review and research ones first (the most dispatched), then `web-reader`,
   `searcher`, `writer`, `runner`. One real dispatch of each in a fresh `claude -p`, measured.
4. Team contract.
5. `CLAUDE.md` index.
6. Roll-out by `install.sh --update`, per project, on the owner's go.

## Left to the builder

- The map's exact syntax, how a role without Read is recognised, and whether the hook is one
  file or `.sh` plus `.cjs`.
- The wording that tells an agent the injected files are already in its context.
- Which candidate sections join the team contract, by the rule in § 3 and within its ceiling.
- Section names in `guides/harness-maintenance.md`.

## Acceptance

1. **No instruction is lost.** Every sentence of `ai-workflow.md` and `CLAUDE.md` is in its old
   file or its new one. Each narrow agent has its audit table with no unplaced sentence.
2. A fresh dispatch of each narrow agent shows, in its transcript: no `CLAUDE.md`, no
   `load: always` rule other than the injected ones, the injected text present, first-call
   input at most 16k tokens (web-reader, searcher, writer, runner), or 16k plus the project's
   own always-loaded rules and root `CLAUDE.md` (review and research agents, before their
   guide). "No `CLAUDE.md`" excepts `.claude/CLAUDE.md` once the agent opens a file under
   `.claude/` (§ After the acceptance replay).
3. A fresh `/feature-flow` peer dispatch carries `team-contract.md` in its first call.
4. One `/adversarial-review` replay on a past case (memory note
   `thoroughness-knobs-verification-refs`): the confirmed findings of the earlier run are found
   again. Outcome: not met, so the review and research agents load everything again
   (§ After the acceptance replay).
5. `install.sh --update` on a project whose root `CLAUDE.md` is over its room prints the
   warning, and a role that maps `root-claude-md` is told to Read that file. (No shipped role
   maps it since the replay; the fixtures use a map of their own.)
6. `harness-check` passes in the harness repo and in one installed project of each pack
   combination; the three ceilings are in force.
7. `dispatch-load.py` after roll-out shows the narrow agents' medians under the limits of 2.

## After the acceptance replay

**Acceptance 4 failed.** It replayed a past thorough `/adversarial-review` of a small SDK migration
on the same tree twice: with this branch's harness (hunters narrowed, ≈15.2k tokens at dispatch)
and with the pre-branch harness (hunters loading everything, ≈35.4k). Distinct findings per
round:

| Harness | Rounds |
|---|---|
| this branch, narrowed | 2, 1, 1 |
| pre-branch, full loading (control) | 5 |
| pre-branch, full loading (the original run) | 4 and a nit, 3, 4 |

The control also found a major the narrowed hunters missed in nine hunts, and a breach of a rule in
the owner's global `CLAUDE.md`, which narrowed hunters can no longer see. A thorough hunter ends at
146k–190k tokens, so the 20k saved at dispatch is about a tenth of its cost.

**Decision (owner, 2026-12-10).** `adversarial-reviewer`, `review-judge`, `research-critic` and
`research-judge` load everything again; the helpers stay narrow.

**What it changed.**

- § 2: only `web-reader`, `searcher`, `writer` and `runner` are narrow. The four agents have no
  `omitClaudeMd` and no map entry (with native loading, an entry would load their rules twice);
  their files say again to Read `rules/research-discipline.md` and the project guide index.
  `harness-check` fails if either comes back without new evidence.
- Decisions 4 and 5 now apply to any future narrow role that maps `project-always` or
  `root-claude-md`. No shipped entry uses either word; the hook keeps both, with their tests.
- The installer's warnings come from `--plan` for every role in the installed map, one line per
  file, and name the roles in map order instead of "review agents": `root CLAUDE.md is <n>
  characters, over the <room> a hook can inject: <roles> are told to Read it instead. …`, the same
  for a project file, and `<role>'s files need more than four chunks: <paths> are left out and
  named for reading.` The `--doctor` helpers line names the roles that receive the project index
  without `project-always`.

**Corrections.**

- Sizes are UTF-8 bytes, not characters: the probes used ASCII, so bytes are the stricter reading.
  A chunk is at most 9,000 bytes with its header; a file's room is about 8,860–8,885 bytes, by the
  length of its path. The warning sentences keep the word "characters".
- Acceptance 2's "no `CLAUDE.md`" does not hold for an agent that opens a file under `.claude/`:
  Claude Code then loads `.claude/CLAUDE.md` as a nested file, `omitClaudeMd` or not.
- Before narrowing any agent that judges work, replay a past review with it and with the full
  loading, and compare the findings.
