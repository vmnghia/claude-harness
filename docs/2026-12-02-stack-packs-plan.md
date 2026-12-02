# Stack packs: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a stack-neutral `core/` plus four packs (`browser`, `node-ts`, `react`, `nextjs`)
that a project selects in `project.md` and that `install.sh --update` keeps current like core.

**Architecture:**
- `packs/<name>/` mirrors `.claude/`; `install.sh` installs core plus the selected packs as one
  file set, tracked in one manifest that records `packs <names>`.
- Selection comes from `project.md`'s `json harness` block (`"packs"`), read through
  `core/hooks/lib/project-config.cjs`. Absent or `null` = every pack.
- Core roles reach pack content only through always-loaded pack indexes
  (`rules/packs/<name>/index.md`); a testing guide declares its **surface**, and a scenario's
  `surface:` (absent = `browser`) picks the guide.
- `harness-check.sh` learns which packs are on, skips a pack's checks visibly when it is off, and
  gains § 5l for the packs themselves.

**Tech Stack:** bash (`install.sh`, `harness-check.sh`), Node ≥18 one-liners, Markdown agent,
rule and guide files with YAML frontmatter.

**Spec:** [2026-12-02-stack-packs-design.md](./2026-12-02-stack-packs-design.md) (approved
2026-12-02) and its line-level input
[2026-12-02-stack-packs-inventory.md](./2026-12-02-stack-packs-inventory.md) (at `968e564`).
Executors read both; this plan does not repeat the design's reasoning.

## Global Constraints

- **Branch:** `feat/stack-packs`, created on the owner's go. Never commit on `main`. Never push.
  `git switch` / `git restore`, never `git checkout`.
- **Commits:** conventional subjects as in `git log` (`feat(harness): …`, `refactor(harness): …`,
  `docs(harness): …`). The message ends with the `Co-Authored-By:` line only, no session link.
- **Public repo:** no adopting project's name, path or ticket anywhere. `bash scripts/leak-check.sh`
  must print `clean` before every commit (the pre-commit hook runs it on staged files too).
- **Test command:** `bash core/scripts/harness-check.sh` from the repo root, 300 s timeout.
  Baseline at `1f9380b`: `harness-check: ALL GREEN`. One section:
  `bash core/scripts/harness-check.sh 2>/dev/null | sed -n '/== 5l/,/== 6/p'`.
- **Red first:** every new check is added and seen to FAIL before the change that makes it pass.
- **Exact names** (grepped; spell them exactly):
  - packs `browser`, `node-ts`, `react`, `nextjs`; requirements: `react` → `node-ts`;
    `nextjs` → `browser`, `node-ts`, `react`; `browser` and `node-ts` → none.
  - `project.md` key `"packs"`; template value `null`.
  - `packs/<name>/requires`: one pack name per line; never installed.
  - pack index `rules/packs/<name>/index.md`, frontmatter `load: always`, a table with columns
    `Guide | Consumers | Surface | Main session reads it when…`.
  - browser testing guide `guides/packs/browser/testing.md`, Surface `browser`.
  - manifest header line `packs <resolved names, space-separated, sorted>`; `packs` alone = none.
  - scenario / repro-brief line `surface: <name>`; absent = `browser`.
  - messages: `install: unknown pack "<x>" (known: browser nextjs node-ts react)`;
    `install: pack "<a>" requires "<b>": add it to "packs" in .claude/project.md`;
    `install: <rel> is in both <packA> and <packB>`;
    doctor `  packs: installed <list> · project.md <list>` and
    `  packs changed: run install.sh --update`;
    tester `not_run` reason and repro-driver `block_reason`: `no testing guide for <surface>`;
    harness-check skip line `  SKIP  <desc> (pack <name> not installed)`.
- **No core file names a specific pack's path** (`(rules|guides|scripts)/packs/(browser|node-ts|react|nextjs)/`
  must not occur under `core/`). Generic `rules/packs/<name>/index.md` is allowed.
- **No lost instruction** (design Acceptance 1): each content task ends with the split review in
  its last step before the commit.

## Review Focus

1. **An install made before this change** (manifest with no `packs` line, `project.md` with no
   `"packs"` key) runs `--update`: nothing is retired, nothing new is reported missing, and
   `--doctor` says `installed all`. Pinned in Task 2.
2. **A `project.md` whose `json harness` block does not parse:** `project-config.cjs` prints
   nothing, so every pack installs, exactly as for an absent key; `--update` must not retire a
   pack because of a typo. Pinned in Task 1 (bad JSON → all packs).
3. **A pack file edited locally, then its pack deselected:** kept with a warning and still listed
   by `--doctor`, never deleted; reselecting it does not overwrite the edit. Pinned in Task 2.
4. **A spec written before surfaces existed** in a project without the browser pack: every
   scenario reports `not_run` with `no testing guide for browser`, never `pass` and never a
   guessed flow. Pinned in Task 4 (documented token checks).
5. **A project guide index with no `Surface` column** (every existing one): still valid,
   `harness-check` § 5e unchanged, and its guides are not testing guides. Pinned in Task 4.

---

### Task 1: Pack layout and the selection on a fresh install

**Files:**
- Create: `packs/{browser,node-ts,react,nextjs}/rules/packs/<name>/index.md` (frontmatter
  `load: always`; one sentence on what the pack covers; the empty four-column table)
- Create: `packs/react/requires` (`node-ts`), `packs/nextjs/requires` (`browser`, `node-ts`,
  `react`, one per line)
- Modify: `install.sh` (header comment, file set, selection, validation, manifest)
- Modify: `project-template/project.md` (`"packs": null` in the block, one description bullet)
- Test: `core/scripts/harness-check.sh`, new `== 5l. Packs (2026-12-02) ==` before `== 6.`

**Interfaces:**
- Produces, in `install.sh`:
  - `known_packs` → prints the directory names under `$SRC/packs`, sorted, space-separated.
  - `selected_packs` → prints the resolved selection: from
    `CLAUDE_PROJECT_DIR="$TARGET" node "$CORE/hooks/lib/project-config.cjs" packs`; empty output
    (absent, `null`, no project.md, bad JSON) → all known packs; `[]` → empty; else the array.
  - `check_selection <names>` → exits 2 with the exact messages above on an unknown name or a
    missing requirement; prints nothing on success. Runs before any write, in every mode.
  - `install_set` → one line per file, `<abs source path><TAB><rel path>`: core's files (minus
    `settings.json`) then each selected pack's (minus `requires`); exits 2 on a rel path two
    sources share.
  - manifest: `write_manifest` adds `packs <names>` after `source`; `man_entries` skips it
    (`^(#|version |source |packs( |$))`).
- Consumed by Tasks 2, 3 and 8.

- [ ] **Step 1: Write the failing fixtures** in § 5l, inside the existing
  `if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]` guard, each in its own `mktemp -d`
  git repo, cleaned up after:
  - `install, no project.md: all packs installed` — manifest has `packs browser nextjs node-ts
    react` and `.claude/rules/packs/nextjs/index.md` exists.
  - `install with "packs": []: core only` — seed `.claude/project.md` (template with the block's
    value set) first; no `.claude/rules/packs/` directory; manifest line is exactly `packs`.
  - `install with "packs": ["node-ts"]: only node-ts` — node-ts index present, browser absent.
  - `install refuses an unknown pack` — `["nope"]`: exit 2, the exact message, no `.claude/`
    files besides the seeded project.md.
  - `install refuses a missing requirement` — `["nextjs"]`: exit 2, message names `browser`.
  - `install: bad JSON in the harness block → all packs` (Review Focus 2).
  - `install: requires files are never installed` — no `requires` under `.claude/`.
  - `install refuses a path two packs share` — in a temp copy of `install.sh`, `core/` and
    `packs/` (`cp -r`), add `packs/react/rules/packs/node-ts/index.md`; exit 2, message names
    both packs.

- [ ] **Step 2: Run and see them fail**
  Run: `bash core/scripts/harness-check.sh 2>/dev/null | sed -n '/== 5l/,/== 6/p'`
  Expected: the eight new lines print `FAIL`.

- [ ] **Step 3: Create the four pack skeletons and the two `requires` files.**

- [ ] **Step 4: Implement the selection in `install.sh`:** the functions above; `install` mode
  copies from `install_set`; `check_selection` before the conflict check; `--help` text and the
  header comment describe `packs/` and `"packs"`.

- [ ] **Step 5: Add `"packs": null` to `project-template/project.md`** with a bullet: what each
  pack covers, `null` = all, `[]` = core only, the requirements, "edit, then
  `install.sh --update`".

- [ ] **Step 6: Run the full check.** Expected: `harness-check: ALL GREEN`.

- [ ] **Step 7: Commit** `feat(harness): packs/ and the pack selection on install`.

### Task 2: `--update` and `--doctor` follow the selection

**Files:**
- Modify: `install.sh` (`update` and `doctor` modes)
- Test: `core/scripts/harness-check.sh` § 5l

**Interfaces:**
- Consumes: Task 1's `selected_packs`, `check_selection`, `install_set`, the manifest line.
- Produces: `in_set <rel>` (true when the rel path is in the current `install_set`); the retire
  loop retires any manifest entry not `in_set` (was: not in `$CORE`), with the existing
  unedited-moves / edited-stays rule. A manifest with no `packs` line reads as `all`.

- [ ] **Step 1: Write the failing fixtures** (§ 5l):
  - `update: deselecting a pack retires its unedited files` — install all, set `["node-ts"]`,
    `--update`: `rules/packs/nextjs/index.md` is under `.harness-retired/<version>/`.
  - `update: a deselected pack's edited file is kept` — append a line to
    `rules/packs/browser/index.md` before deselecting; it stays, the output says `kept`, and
    `--doctor` still lists it (Review Focus 3).
  - `update: reselecting brings the pack back and keeps the edit` — select all again: nextjs
    index back; the edited browser index unchanged, no overwrite.
  - `update: a pre-packs install changes nothing` — install, delete the manifest's `packs` line,
    `--update`: `0 retired`, and no `new in core, not installed` from `--doctor` (Review Focus 1).
  - `doctor: reports a packs mismatch` — installed all, project.md `["node-ts"]`, no update:
    output has both exact doctor lines.
  - `doctor: an unselected pack's files are not "new in core, not installed"`.
  - `update refuses an invalid selection before changing anything` — manifest unchanged.

- [ ] **Step 2: Run and see them fail.** Expected: seven `FAIL`.

- [ ] **Step 3: Implement** the update loop over `install_set`, `in_set` retirement, the doctor
  lines (`installed` from the manifest, `project.md` from `selected_packs`), and the "new in
  core" loop over `install_set`.

- [ ] **Step 4: Run the full check.** Expected: `ALL GREEN`.

- [ ] **Step 5: Commit** `feat(harness): install --update and --doctor follow the pack selection`.

### Task 3: harness-check knows which packs are on

**Files:**
- Modify: `core/scripts/harness-check.sh` (helpers near `ok`/`fail`; § 5l static checks)

**Interfaces:**
- Produces (used by Tasks 4–8):
  - `pack_on <name>` → true in the source repo (`$H = $ROOT/core`); in an install, true when the
    manifest's `packs` line names it or there is no `packs` line.
  - `pf <name> <rel>` → path of a pack file: `$ROOT/packs/<name>/<rel>` in the source repo,
    `$H/<rel>` in an install.
  - `pskip <desc> <name>` → prints `  SKIP  <desc> (pack <name> not installed)`.

- [ ] **Step 1: Write the failing static checks** (source repo only):
  - `every pack has rules/packs/<name>/index.md with load: always`.
  - `every pack index has the Guide | Consumers | Surface table header`.
  - `every requires line names a known pack`.
  - `no core file names a specific pack's path` (the regex in Global Constraints over `core/`).
  - In both repo and install: `pack_on` / `pf` / `pskip` self-test: with a temp manifest
    `packs node-ts`, `pack_on browser` is false and `pskip` prints the exact line.
- [ ] **Step 2: Run and see the new checks fail** (index header and helpers missing).
- [ ] **Step 3: Implement the helpers; give each skeleton index the table header.**
- [ ] **Step 4: Run the full check.** Expected: `ALL GREEN`.
- [ ] **Step 5: Commit** `feat(harness): harness-check is pack-aware`.

### Task 4: Surfaces and the browser testing guide

**Files:**
- Create: `packs/browser/guides/packs/browser/testing.md` — the "how" for a browser surface:
  tester step 3 and its browser lines of step 2 (profile check via `list_pages`, cert bypass),
  repro-driver steps 3–7 and its browser preconditions (locked profile → `AWAITING_HUMAN`, close
  your tab), the meaning of the brief fields `device` / `variant` / `build_mode`, the real-user-flow
  rule from `rules/bug-fixes.md` § Mimic the real user flow (without `router.push`, which is
  Task 7's), and the chrome-devtools wording of the spec template's Repro Steps and Test
  Scenarios (for Planner). Inventory § Agents and § Guides give the lines.
- Modify: `packs/browser/rules/packs/browser/index.md` — one row: `testing.md`, consumers
  `tester, repro-driver, incident-investigator, planner`, Surface `browser`.
- Modify (neutral wording; inventory lines): `core/agents/tester.md`,
  `core/agents/repro-driver.md`, `core/agents/incident-investigator.md` (repro brief gains
  `surface:`), `core/agents/planner.md`, `core/templates/spec-template.md` (each scenario gets a
  `surface:` line; Repro Steps worded neutrally), `core/rules/bug-fixes.md` (§ Mimic the real
  user flow: neutral rule, "how" in the testing guide), `core/guides/ai-workflow.md` (Tester row,
  line 109 "browser-only"), `core/guides/research-workflow.md` (status rows 143, 146: repro-driver
  `console[]`/`network[]` described as "browser surface only"), `core/commands/tester.md`
  (description), `core/CLAUDE.md`
  § Guides note on `Surface` for project indexes.
- Test: `core/scripts/harness-check.sh` § 5l and the existing pins (inventory § harness-check
  pins).

**Interfaces:**
- Consumes: Task 3's `pack_on`, `pf`, `pskip`.
- Produces: the lookup sentence every role uses, verbatim: "Drive each scenario as the testing
  guide for its surface says: the guide whose `Surface` is the scenario's `surface:` (absent:
  `browser`) in `rules/packs/*/index.md` or `rules/project/guides-index.md`." and the no-guide
  outcomes (tester `not_run`, repro-driver `BLOCKED`, planner Open Questions), each with the
  reason `no testing guide for <surface>`.

- [ ] **Step 1: Write the failing checks:**
  - core: tester, repro-driver, planner and incident-investigator contain the lookup sentence's
    key token `testing guide for its surface`; tester and repro-driver contain
    `no testing guide for`; spec template contains `surface:`.
  - core: tester.md and repro-driver.md contain none of `navigate_page`, `take_snapshot`,
    `evaluate_script`, `emulate`, `list_pages` outside the `tools:` frontmatter line.
  - browser pack (via `pack_on browser` / `pf`, else `pskip`): `testing.md` contains
    `navigate_page`, `ignoreCache`, `getBoundingClientRect` and `Surface` row `browser`.
  - Review Focus 5: an install fixture with a `rules/project/guides-index.md` that has no
    `Surface` column still passes § 5e (its guides listed, no FAIL).
- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Write `testing.md` and the index row; make the core files neutral.** Keep in core
  every token the existing checks pin there (inventory § harness-check pins): `dispatcher_session`
  stays in tester.md and repro-driver.md as part of the neutral lock precondition;
  `RED CHECK`, `repro: yes`, `expected (unfixed)`, `expected (fixed)`, `positive_control`,
  `.claude/runs/<run-slug>-evidence/`, `not_run`, `never \`pass\``, `source tree` stay. Output
  blocks keep their field names; descriptions become neutral (design § Output blocks).
- [ ] **Step 4: Run the full check.** Expected: `ALL GREEN`.
- [ ] **Step 5: Split review (Acceptance 1).** For each modified core file:
  `git diff -U0 HEAD -- core/<file> | sed -n 's/^-//p' | grep -v '^--' > /tmp/removed` then show
  the lines not found verbatim in `packs/`: `grep -vxFf <(cat $(find packs -type f)) /tmp/removed`.
  Every line printed must be accounted for: reworded into core, reworded into the pack, or
  deliberately dropped as a duplicate. List the accounting in the commit body.
- [ ] **Step 6: Commit** `refactor(harness): surfaces, and the browser testing guide moves to the browser pack`.

### Task 5: Browser verification and the remaining browser lines

**Files:**
- Create: `packs/browser/rules/packs/browser/verification.md` — `paths:` web globs
  (`**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,html,css,scss,sass,less}` plus `**/*.cshtml` for
  server-rendered pages); the inventory's browser sections of `rules/verification.md`
  (chrome-devtools as the tool, pristine SSR HTML, SDK intercepts, cert and HSTS, UA emulation,
  layout shift, scroll smoothness, the local production build check), minus the React and Next
  parts (Task 7).
- Modify: `core/rules/verification.md` — keeps the neutral parts (intro reworded: "build and
  type-check are not verification; exercise the running app on its surface"), fixtures (React-key
  example replaced by a neutral one), tests and restart waits, the object-shape check, killing by
  PID; its `paths:` stays the broad list it has today.
- Modify: `core/rules/research-discipline.md` §3 (move the viewport-position and
  `console.error` bullets to the browser verification rule), `core/guides/ai-workflow.md`
  § Verification rule (inherited) → a pointer to the verification rules, `core/rules/multi-session.md`
  rows naming Lighthouse/headless Chrome for the *app* (the Chrome profile rows stay),
  `core/rules/plugin-skills.md` line 22.
- Test: § 5l.

- [ ] **Step 1: Failing checks:** core `rules/verification.md` contains none of
  `chrome-devtools`, `navigate_page`, `iPhone`, `HSTS`; the browser verification rule exists
  with `paths:` and contains `initScript`, `HSTS`, `iPhone` (`pack_on browser`, else `pskip`);
  § 5e's class checks pass for the new rule.
- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Move and reword.**
- [ ] **Step 4: Full check.** Expected: `ALL GREEN`.
- [ ] **Step 5: Split review** as in Task 4 Step 5.
- [ ] **Step 6: Commit** `refactor(harness): browser verification moves to the browser pack`.

### Task 6: The node-ts pack

**Files:**
- Move: `core/scripts/eslint-summary.cjs` → `packs/node-ts/scripts/eslint-summary.cjs` (installs at
  the same `.claude/scripts/eslint-summary.cjs`).
- Create: `packs/node-ts/rules/packs/node-ts/conventions.md` (`paths:`
  `**/*.{ts,tsx,js,jsx,mjs,cjs}`): import aliases, JSDoc, the `string.ts` and plain-`node`
  examples. `packs/node-ts/guides/packs/node-ts/lint.md`: the ESLint recipe, the eslint-summary
  output lines, npm/pnpm/yarn normalisation; consumers `runner` and the main session; index row.
- Modify: `core/rules/code-conventions.md` (generic helpers, worded neutrally; icons go in
  Task 7), `core/rules/delegation.md` (report-only lint stays; recipe → "the lint guide your
  packs or project index name"), `core/agents/runner.md` (§ Lint and the output field `lint:`
  worded neutrally), `core/agents/reviewer.md` ("passing tsc" → the project's type-check),
  `core/agents/coder.md` lines 46, 69–70, `core/agents/searcher.md` 41–43, 52,
  `core/rules/multi-session.md` `node_modules` and `nodemon` lines, `core/agents/tester.md`
  line 52 (`nodemon`).
- Test: the eslint-summary checks (inventory: 12, 285–301, 942–979, 1766–1777) switch to
  `pf node-ts scripts/eslint-summary.cjs` under `pack_on node-ts`, else `pskip`; 912
  (project-template recipe) unchanged.

- [ ] **Step 1: Failing checks:** core contains no `eslint-summary` outside `CLAUDE.md`'s
  maintenance list and harness-check; `pf node-ts scripts/eslint-summary.cjs` exists; core
  `rules/code-conventions.md` has no `JSDoc`.
- [ ] **Step 2: Run and see them fail** (and the eslint checks fail on the moved path).
- [ ] **Step 3: Move and reword; repoint the eslint checks.**
- [ ] **Step 4: Full check.** Expected: `ALL GREEN`, and an install with `["browser"]` prints
  `SKIP … (pack node-ts not installed)` for the eslint checks.
- [ ] **Step 5: Split review** as in Task 4 Step 5.
- [ ] **Step 6: Commit** `refactor(harness): the node-ts pack (lint recipe, conventions)`.

### Task 7: The react and nextjs packs

**Files:**
- Create: `packs/react/rules/packs/react/conventions.md` (`paths:` `**/*.{tsx,jsx}`): icons as
  components (`rules/code-conventions.md` 12–29). `packs/react/rules/packs/react/verification.md`
  (`paths:` same): the hydration probe and layout-shift React parts, the React-key fixture
  example. `packs/react/guides/packs/react/review.md`: reviewer's React items (re-renders,
  effects, hydration, script loading, global CSS); consumer `reviewer`.
- Create: `packs/nextjs/rules/packs/nextjs/nextjs.md` (`paths:`
  `**/*.{ts,tsx,js,jsx}`, `next.config.*`): `.next/` shared build output, `window.next`, the SSR
  review items, the `router.push` ban, the pristine-SSR specifics. Versioned docs URLs go here
  too, as a `load: always` bullet in `packs/nextjs/rules/packs/nextjs/index.md` (research needs
  it without touching code).
- Modify: `core/agents/reviewer.md` (checklist: "plus your packs' review guides"),
  `core/agents/designer.md` line 17 ("the project's conventions"), `core/rules/research-discipline.md`
  (§2 docs-URL bullet → "pin versioned docs URLs; your packs name the stack's", the memory name
  stays in the provenance note), `core/rules/multi-session.md` `.next/` row,
  `core/agents/coder.md` 48, `core/agents/searcher.md` `.next/`, `core/guides/ai-workflow.md`
  capsule lines 45, 48–49 (test cookies → "the testing guide's preconditions"; "SSR version
  precedence" → the nextjs rule), `packs/browser/…/testing.md`
  and `packs/browser/…/verification.md` lose any Next/React line they kept.
- Test: § 5l.

- [ ] **Step 1: Failing checks:** core contains none of `router.push`, `window.next`,
  `__REACT_DEVTOOLS_GLOBAL_HOOK__`, `nextjs.org`, `FC<SVGProps>` outside `hooks/` defaults and
  labelled examples (`skills/find-skills`, `guides/adversarial-review.md`); the react and nextjs
  files exist (`pack_on`, else `pskip`).
- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Move and reword.**
- [ ] **Step 4: Full check.** Expected: `ALL GREEN`.
- [ ] **Step 5: Split review** as in Task 4 Step 5.
- [ ] **Step 6: Commit** `refactor(harness): the react and nextjs packs`.

### Task 8: Docs and the acceptance fixtures

**Files:**
- Modify: `core/CLAUDE.md` (a `## Packs` section: what a pack is, the four, the selection, the
  indexes, surfaces; the rules list notes which rules moved), `README.md` (packs in the install
  steps), `install.sh` header comment if Task 1 left anything out.
- Test: § 5l acceptance fixtures.

- [ ] **Step 1: Failing fixtures:**
  - **Acceptance 2:** install with `["node-ts"]`; grep every installed file for
    `chrome-devtools|navigate_page|React|Next\.js|nextjs|router\.push|\.next/` and fail on any
    hit outside the allowlist: agent `tools:` lines, `agents/designer.md`,
    `rules/multi-session.md` Chrome-profile rows, `agents/research-lead.md` profile lines,
    `guides/thoroughness.md` knob reasons, `guides/research-workflow.md` profile lines,
    `CLAUDE.md` prerequisites line, `hooks/`, `skills/find-skills/`,
    `guides/adversarial-review.md`.
  - **Acceptance 3** (opt-in, it installs seven times: runs only when `HARNESS_CHECK_COMBOS=1`,
    else prints `  SKIP  pack combinations (set HARNESS_CHECK_COMBOS=1)`): for each valid combination (`[]`, `["browser"]`, `["node-ts"]`,
    `["browser","node-ts"]`, `["node-ts","react"]`, `["browser","node-ts","react"]`, all), install
    into a temp repo and run its installed `harness-check.sh`; each exits 0, and the output has a
    `SKIP … (pack <x> not installed)` line for each absent pack that has pinned checks.
  - **Acceptance 4:** Task 2's round-trip fixtures already cover it; reference them by name.
- [ ] **Step 2: Run and see Acceptance 2 or 3 fail if anything leaked;** fix the leaks in the
  task that owns the line (reopen its commit with a follow-up commit, not an amend).
- [ ] **Step 3: Write the docs.**
- [ ] **Step 4: Full check, twice.** `bash core/scripts/harness-check.sh` → `ALL GREEN`; then
  `HARNESS_CHECK_COMBOS=1 bash core/scripts/harness-check.sh` (600 s timeout) → `ALL GREEN`.
- [ ] **Step 5: Commit** `docs(harness): packs in CLAUDE.md and README, acceptance fixtures`.
- [ ] **Step 6: Owner review of the branch,** then merge on the owner's go. Update the design's
  Status line to "implemented on `feat/stack-packs`, merged <date> (`<sha>`)".

### Task 9: Roll-out to the owner's projects (owner's go per project)

The projects and their packs are in the owner's private notes, not here. For each project, on
the owner's go:

- [ ] **Step 1:** add the `"packs"` line to its `.claude/project.md` (design Decision 8).
- [ ] **Step 2:** `bash <harness>/install.sh --update <project>`; read the retired and
  `.harness-new` lines.
- [ ] **Step 3:** `bash <harness>/install.sh --doctor <project>`: `packs: installed` matches,
  `harness-check: ALL GREEN`.
- [ ] **Step 4:** report to the owner; commit nothing in the project.

The .NET API is not in this task; Task 10 does it.

### Task 10: Migrate the .NET API (owner's gate before the update)

- [ ] **Step 1:** copy its `.claude/` aside (it is gitignored there): `cp -a <project>/.claude
  <scratch>/dotnet-claude-<date>`.
- [ ] **Step 2:** set `"packs": ["browser"]`.
- [ ] **Step 3:** for each locally edited core file (`--doctor` lists 18 at `7d20e66`), diff it
  against its base (`git -C <harness> show <installed version>:core/<file>`) and sort every hunk:
  **covered** (by neutral core or the browser pack: drop), **project-specific** (to
  `rules/project/` or `guides/project/`, indexed in `rules/project/guides-index.md`; its HTTP
  replay guide gets a row with Surface `http`), or **core improvement**. Write the sorting to
  `<scratch>/dotnet-migration.md`.
- [ ] **Step 4: Owner gate.** Show the owner every "core improvement". Approved ones land in the
  harness first (a commit on the harness, then `--update` brings them); rejected ones go to the
  project's own files only if truly project-specific, else they are dropped.
- [ ] **Step 5:** `install.sh --update <project>`; `--doctor` reports zero `edited locally`, and
  the project's `harness-check` is `ALL GREEN` (design Acceptance 5).
- [ ] **Step 6:** tell the owner what moved where; commit nothing in the project. Then tell the
  session that asked for an exclude list (the owner's note names it) that packs shipped.
