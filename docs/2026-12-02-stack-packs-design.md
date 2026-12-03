# Stack packs: a stack-neutral core plus combinable packs

Status: approved by the owner 2026-12-02 (builder check done); implemented on `feat/stack-packs` and merged to `main` 2026-12-03 (`b11fc74`); roll-out (plan Tasks 9–10) pending the owner's go. Paths are relative to `core/` unless they
start with `docs/`, `packs/`, `project-template/` or `install.sh`.

## Intent

The owner wants a clean harness: each project carries only what applies to it, so it costs less
context and nobody reading a project's `.claude/` is misled by instructions that cannot work
there.

Today core assumes one stack: a Next.js web app driven in a browser, written in TypeScript and
linted with ESLint. Every other project pays for that assumption in one of two ways:

- **It rewrites core files in place.** The .NET API project has edited 18 core files (its tester
  replays HTTP requests, its lint recipe is `dotnet format`, its conventions are C#). Every
  `install.sh --update` then leaves merge work: 11 `.harness-new` files on 2026-12-02 alone.
- **It overrides core with project rules.** A second Next.js project carries 14 `rules/project/`
  files, some of which exist to say which core section does not apply.

The request that started this (2026-12-02, from a session adopting the harness into a new
project) asked for a per-project exclude list. The owner rejected it for this design instead
(§ Decisions).

## Evidence

- **Excluding whole files buys almost nothing.** An agent costs its description line (~350
  characters) per session; its body loads only when dispatched. Hooks and templates cost no
  context. The Sentry gate never fires without a Sentry tool. The context cost is in rule
  sections, which a path-based exclude cannot reach.
- **Excluding a file leaves dangling references.** 16 core files name `incident-investigator`;
  `repro-driver` is dispatched only by it.
- **Stack content falls along two separate lines** (inventory of core, 2026-12-02):
  - *how the running app is exercised*: driving a browser through chrome-devtools MCP dominates
    (`agents/tester.md` step 3, `agents/repro-driver.md` steps 3–7, most of
    `rules/verification.md`, `rules/bug-fixes.md` § Mimic the real user flow, the spec
    template's Test Scenarios);
  - *language and framework*: the ESLint recipe and `scripts/eslint-summary.cjs`, JSDoc and
    icons-as-components (`rules/code-conventions.md`), React review items
    (`agents/reviewer.md`), `.next/` and `router.push`, the versioned Next.js docs URL
    (`rules/research-discipline.md` §2).
- **The adopting projects** (owner's own, 2026-12-02):

  | Project | Surface | Language / framework |
  |---|---|---|
  | four web apps | browser | TypeScript, React, Next.js (three App Router, one Pages Router) |
  | one web app with a Node server | browser | TypeScript, React, Vite |
  | one headless worker | Kafka in, Kafka out | TypeScript, Node |
  | one API with two browser pay pages | HTTP, browser | C#, ASP.NET Core |

  Only the API replays HTTP requests; the others' servers speak WebSocket or Kafka.

## Decisions (owner, 2026-12-02)

1. No exclude list, and no per-system switches for the Sentry and Confluence gates.
2. The core `chrome-devtools` skill is deleted: a stale copy of the prerequisite plugin's own
   skill (`968e564`).
3. Core becomes stack-neutral; stack-specific content moves into **packs** that a project
   combines.
4. Packs are **kept up to date like core**: `install.sh --update` refreshes them, with the same
   rules for edited files (`.harness-new`) and retired files.
5. A pack exists only when at least two projects use it. Content that one project needs lives in
   that project's `rules/project/` and `guides/project/`.
6. The packs are `browser`, `node-ts`, `react` and `nextjs`. `react` was added after the builder
   check: React items in `node-ts` would reach the headless worker, which has no React. There is
   no `http` pack and no `dotnet` pack.
7. A project whose `project.md` names no packs gets exactly what it gets today.
8. Per-project packs:

   | Project | Packs |
   |---|---|
   | the four Next.js web apps | `browser`, `node-ts`, `react`, `nextjs` |
   | the Vite web app | `browser`, `node-ts`, `react` |
   | the headless worker | `node-ts` |
   | the .NET API | `browser` (its pay pages) |

9. This project also migrates the .NET API's 18 edited core files into its own project files, so
   that `install.sh --doctor` reports no local edits there.

## Goals

1. Core says **what** each role does and **why**; a pack says **how** for its stack.
2. A project gets only the packs it names, and `--update` keeps them current.
3. Switching packs is an edit to `project.md` plus `--update`; nothing else.
4. `harness-check` passes for every valid pack combination (§ Pack dependencies), and says
   what it skipped.
5. The .NET API ends with zero locally edited core files.

## Non-goals

- Excluding individual core files, or individual sections of them.
- Making agents optional. Every agent stays in core. `designer` stays as it is: it renders its
  own HTML canvases in Chrome, which is the harness's use of the chrome-devtools prerequisite,
  not the project's stack. For the same reason the shared Chrome profile rules in
  `rules/multi-session.md` stay in core.
- Stack-neutral hook defaults. `hooks/lock-gate.sh`'s default heavy commands and
  `hooks/session-context.sh`'s test-runner markers name Node and Next.js commands; a pattern
  that never matches costs nothing, and `project.md` already overrides both.
- Examples. A neutral rule may keep a TypeScript or React example when it is labelled as one
  (`skills/find-skills`, `guides/adversarial-review.md`).

## Anti-goals

- **A dangling reference.** No core file may point at a pack file by path. Core reaches pack
  content only through the pack indexes (§ How roles find pack content).
- **A silent gap.** A role that needs a pack's "how" and finds none says so (§ No testing
  guide); it never falls back to guessing a browser flow.
- **A silent skip.** `harness-check` never passes over a pack's checks without printing a SKIP
  line naming the pack.
- **A behaviour change nobody asked for.** An install whose `project.md` has no `packs` key keeps
  today's content (Decision 7).
- **Drift moved, not removed.** If the .NET API's migration only renames its edits into
  differently named overrides of core text, it has failed.

## Design

### Repository layout

```
core/                  stack-neutral; installed into every project
packs/browser/         installed when the project names "browser"
packs/node-ts/
packs/react/
packs/nextjs/
project-template/
install.sh
```

A pack's tree mirrors `.claude/`: `packs/<name>/<path>` installs at `.claude/<path>`. By
convention a pack's rules live under `rules/packs/<name>/` and its guides under
`guides/packs/<name>/`, so a reader can see what came from which pack. A file that already has a
path projects depend on keeps it: `scripts/eslint-summary.cjs` moves into `packs/node-ts/` but
still installs at `.claude/scripts/eslint-summary.cjs`, because `project.md` lint recipes name
that path. Two packs may not install the same path; `harness-check` fails on a collision.

### Selecting packs

`project.md`'s `json harness` block gains a key, read through `hooks/lib/project-config.cjs`:

```json
"packs": ["browser", "node-ts", "react", "nextjs"]
```

- **Absent or `null`:** every pack. That is today's content, split across core and packs
  (Decision 7).
- **`[]`:** core only.
- **An unknown name:** `install.sh` stops before changing anything and lists the known packs.
- **A selection missing a required pack:** refused the same way (§ Pack dependencies).
- **First install:** there is no `project.md` yet, so it installs every pack and seeds
  `project.md` from the template with `"packs": null` and a line saying how to narrow it. The
  owner narrows it and runs `--update`.

### Pack dependencies

A pack may require others: `nextjs` requires `browser`, `node-ts` and `react`, and `react`
requires `node-ts`, because each one's content is the specific part of theirs. Each pack declares its requirements in one place,
`packs/<name>/requires` (one pack name per line; absent means none). `install.sh` refuses a
selection that leaves a requirement out, naming the missing pack; it never adds one on its own.
The valid combinations are the selections that satisfy every requirement, and only those are
tested.

### Install, update, doctor

- **The manifest** records a header line `packs <names>` (or `packs all`) and tracks pack files
  exactly like core files, one `<hash>  <path>` line each.
- **`--update`** treats the selected packs' files as part of core: new, replaced, kept with
  `.harness-new` or edited locally, as today. A file whose pack is no longer selected is handled
  like a file that left core: retired to `.harness-retired/<version>/` when unedited, kept with a
  warning when edited.
- **`--doctor`** prints the installed packs next to `project.md`'s, and says "packs changed: run
  `install.sh --update`" when they differ. A pack file of an unselected pack is not reported as
  "new in core, not installed".
- **`settings.json`:** packs register no hooks in this design. If one ever needs to, its
  registrations are merged and, on deselection, removed; that is left out until a pack needs it.

### The boundary

Core keeps the role, the statuses, the output block, the team protocol, the safety and
discipline rules, and every rule that is true whatever the stack. A pack takes the steps and
pitfalls that only make sense on its stack. From the inventory:

| Core file | Stays in core | Moves to |
|---|---|---|
| `agents/tester.md` | input, step 1, the dev-server and lock checks of step 2, step 4 (Decide), the team and red-check protocol, the output block | `browser`: step 3 (driving a scenario: navigate, cookies, reload, device emulation, snapshot, console, network, screenshots) and the browser lines of step 2 (profile check, certificate bypass) |
| `agents/repro-driver.md` | role, prod-read-only, step 1, local-env and lock preconditions, step 8 (attempts), resume, statuses | `browser`: steps 3–7 and the browser-shaped brief fields' meaning |
| `rules/verification.md` | "build and type-check are not verification", fixtures, tests and restart waits, the object-shape check, killing by PID | `browser`: chrome-devtools as the tool, pristine SSR HTML, SDK intercepts, certificate and HSTS, device emulation, layout shift, scroll smoothness, the local production build check; `react`: the hydration probe and React examples; `nextjs`: `window.next` and the Next-specific parts of those |
| `rules/bug-fixes.md` | the workflow, "reproduce before fixing", widening the net (worded neutrally) | `browser`: § Mimic the real user flow; `nextjs`: the `router.push` ban |
| `rules/code-conventions.md` | generic helpers in generic files (worded neutrally) | `node-ts`: import aliases, JSDoc; `react`: icons as components |
| `rules/delegation.md`, `agents/runner.md` | report-only lint, the runner's contract | `node-ts`: the ESLint recipe, `eslint-summary.cjs` and its output lines, the npm/pnpm/yarn normalisation |
| `agents/reviewer.md` | the generic checklist | `react`: the React and component-framework items (re-renders, effects, hydration, script loading); `nextjs`: the SSR items |
| `rules/research-discipline.md` | everything else | `nextjs`: the versioned docs URL bullet; `browser`: the viewport-position and `console.error` bullets of §3 |
| `templates/spec-template.md` | the sections, `repro: yes`, `expected (unfixed)` / `expected (fixed)` | `browser`: the chrome-devtools wording of Repro Steps and Test Scenarios, as a fill-in note the pack index points Planner to |
| `rules/multi-session.md` | the Chrome profile rules (harness use) and everything else | `nextjs`: the `.next/` example row; `node-ts`: `node_modules`, `nodemon` |
| `agents/coder.md`, `searcher.md`, `planner.md`, `incident-investigator.md`, `research-lead.md`, `CLAUDE.md`, guides | the text, reworded where one line names a stack | the stack lines, where they carry instructions rather than examples |

The line-level map is [2026-12-02-stack-packs-inventory.md](./2026-12-02-stack-packs-inventory.md),
taken at `968e564`; it is the builder's input and is not repeated here.

### How roles find pack content

Rules need nothing new: a pack's rules load like core rules, by their class. `rules/packs/browser/
verification.md` is class 3, with web file globs; `rules/packs/node-ts/code-conventions.md` is
class 3, with TypeScript and JavaScript globs.

Guides need an index, as project guides already have one (`rules/project/guides-index.md`). Each
pack ships `rules/packs/<name>/index.md`, class 1 (`load: always`), at most a short table: each
of the pack's guides, the roles that Read it, and when the main session reads it. The browser
pack's index names its **testing guide** (`guides/packs/browser/testing.md`) for `tester`,
`repro-driver`, `incident-investigator` (repro briefs) and `planner` (scenarios).

Core roles say, in place of the browser steps: "Drive each scenario as the testing guide for its
surface says."

### Surfaces

A **surface** is how a scenario reaches the running app: `browser`, or a name a project chooses
for its own (`http`, `kafka`). A project may have several: the .NET API has the browser pack's
guide for its pay pages and its own guide for HTTP replays.

- **A testing guide declares its surface.** The pack index and `rules/project/guides-index.md`
  get a `Surface` column; the browser pack's testing guide says `browser`. A row with no surface
  is an ordinary guide, so existing project indexes stay valid unchanged.
- **A scenario names its surface** with a `surface:` line in the spec's Test Scenarios and in a
  repro brief. Planner and incident-investigator always write it from now on.
- **Absent means `browser`**, so every existing spec and brief behaves as today.
- Goal 3 is about switching packs. A project with a surface no pack covers writes its own testing
  guide once, as project work.

### No testing guide

When no index names a testing guide for a scenario's surface (a project without the browser
pack, given a spec with no `surface:` line, lands here and is told why):

- `tester` reports the scenario `not_run` with the reason "no testing guide for <surface>". The
  status contract does not change: `not_run` exists and the lead already reports it as not
  verified.
- `repro-driver` returns `BLOCKED`, `block_reason: "no testing guide for <surface>"`.
- `planner` writes the scenario anyway and lists the missing guide under Open Questions.

### Output blocks

Field names stay, so the contract linters and the run documents keep working. The descriptions
become neutral: `evidence` is a path of any type under `.claude/runs/<run-slug>-evidence/`;
`console` becomes "relevant console or log lines". Browser-only fields of `repro-driver`
(`viewport_position`, `network[]`) stay, documented as "browser surface only".

### harness-check

- **In the harness repo** it checks core plus every pack, as one tree. A collision of paths
  between packs, a pack without an index, or a core file that names a `packs/` path fails.
- **In an install** it reads the manifest's `packs` line. A check that pins a pack's content runs
  when that pack is installed and otherwise prints `SKIP <check> (pack <name> not installed)`.
- The checks that pin text which moves (tester and repro-driver tokens, the knob table's reasons,
  the lint recipe, the spec template's browser wording) move with the text: they pin the pack
  file in the repo and in installs that have the pack.
- New fixtures, in the style of the existing `install.sh` fixtures: absent `packs` installs all;
  `[]` installs core only; an unknown pack refuses; deselecting a pack retires its unedited files
  and keeps an edited one; reselecting brings them back; `--doctor` reports a packs mismatch; a
  role with no testing guide is documented to report `not_run` / `BLOCKED`.

### `project-template/project.md`

The `json harness` block gains `"packs": null` with a description line (what each pack covers,
and that `null` means all). § External systems keeps its row for browser automation.

### Migrating the .NET API

`.claude/` is gitignored in that project, so the migration starts by copying its `.claude/` aside.

1. Its `project.md` gets `"packs": ["browser"]`.
2. For each of its 18 edited core files, diff the file against the core version it was installed
   from, and sort each local change into one of three:
   - **already covered** by the neutral core or the browser pack: dropped;
   - **specific to this project**: moved into `rules/project/` (a rule) or `guides/project/` (a
     guide listed in its `guides-index.md`), for example the HTTP-replay testing guide, the C#
     conventions, the `dotnet format` lint recipe;
   - **a core improvement** that every project should have: proposed to the owner for core.
3. **The owner's verdicts first.** Every "core improvement" is shown to the owner before the
   update. An approved one lands in core (and reaches every project). A rejected one moves to the
   project's own files only if it is truly specific to that project; otherwise it is dropped.
   Nothing is parked in an override of core text.
4. `install.sh --update`, which now replaces the 18 files with the new core and browser pack.
5. `install.sh --doctor` reports zero edited files, and the project's `harness-check` passes.

Its testing guide for HTTP replays becomes the reference for any project with a non-browser
surface.

## Order of work

1. The mechanism, with no content moved: `packs/` with three empty packs, selection, manifest,
   `--update`, `--doctor`, the harness-check pack awareness and fixtures.
2. The `browser` pack (the largest move), with the neutral wording of the roles that use it.
3. The `node-ts` pack.
4. The `react` and `nextjs` packs.
5. `project-template/`, `CLAUDE.md`, `README.md`.
6. Roll-out: each project's `project.md` gets its `packs` line (Decision 8), then `--update`.
7. The .NET API migration.

Steps 2 to 4 each leave the repo green; until step 6 every install still gets all packs.

Steps 6 and 7 touch the owner's projects. They run in the owner's session, one project at a time
on the owner's go; the projects' paths are the owner's and stay out of this public document. Edits
in those repos are left uncommitted for the owner to review.

## Left to the builder

- File names inside each pack, beyond the indexes and the browser testing guide.
- The rewording of interleaved lines, guided by the inventory.
- Whether a rule split between core and a pack keeps one file name in both places
  (`rules/verification.md` and `rules/packs/browser/verification.md`) or a distinct one.

## Acceptance

1. **No instruction is lost.** Every instruction in today's core is present in core plus all
   packs, reworded only where this design says. Checked once, by a review of each moved file's
   split (today's file against its core and pack halves), and kept by fixtures that pin the
   moved tokens in their new homes.
2. With `"packs": ["node-ts"]`, no installed file mentions chrome-devtools, React or Next.js except
   the harness's own Chrome use (`designer`, the profile rules) and labelled examples.
3. Every valid pack combination passes `harness-check`, with SKIP lines for the absent packs.
4. Deselecting and reselecting a pack round-trips without losing an edited file.
5. The .NET API reports zero edited core files, and its `harness-check` passes.
