# Readiness: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a readiness agent that, on the final tree, proves the changed lines are tested, checks
what the diff's docs claim, notices code the review never saw, and routes what it finds to Coder;
and hunters that can no longer drop a suspected defect unseen.

**Architecture:**
- Three new agents: `readiness` (lead: delta check, dispatches the other two, writes the readiness
  file), `test-prover` (mutants in a throwaway worktree), `fact-checker` (doc claims against this
  repo and related repos). All load everything; none lists SendMessage.
- The mechanical parts are scripts, not prose: `scripts/prover.cjs` owns the worktree's life and
  every mutant run; `scripts/tree-delta.sh` compares today's diff with the review's snapshot.
- The flows dispatch `readiness` after the gate and relay its findings to the Coder in the run;
  `/readiness` dispatches it by hand. The hunt reply gains `set_aside`.

**Tech Stack:** Markdown agent, command and guide files with YAML frontmatter; Node ≥18 CommonJS
(`.cjs`); bash (`harness-check.sh`, `tree-delta.sh`, the Bash gate).

**Spec:** [2026-12-10-readiness-design.md](./2026-12-10-readiness-design.md) (approved 2026-12-10).
Executors read it; this plan does not repeat its reasoning.

## Global Constraints

- **Branch:** `feat/readiness`, created on the owner's go. Never commit on `main`. Never push.
  `git switch` / `git restore`, never `git checkout`.
- **Commits:** conventional subjects as in `git log`. The message ends with the `Co-Authored-By:`
  line only, no session link.
- **Public repo:** no project name, path, ticket or person anywhere. `bash scripts/leak-check.sh`
  prints `clean` before every commit.
- **Test command:** `bash core/scripts/harness-check.sh` from the repo root, 400 s timeout;
  baseline `harness-check: ALL GREEN` on `main`. One section:
  `bash core/scripts/harness-check.sh 2>/dev/null | sed -n '/== 5n/,/== 6/p'`.
- **Red first:** every new check is added and seen to FAIL before the change that makes it pass.
- **Agent files load at session start:** test agent, hook and settings changes in a fresh
  `claude -p`, in a throwaway install at `<repo>/.tmp-rc-project/`, deleted before the commit.
- **No edit to a `load: always` core rule** (`CLASS1_MAX` has 10 bytes of headroom). An exception
  an agent needs is written in that agent's file.
- **`core/CLAUDE.md` ceiling:** 6,500 bytes today with 63 free. Task 6 raises it to **7,000** in
  the commit that adds the new rows, and says so in the message. Nothing else raises it.
- **The new agents:** no `omitClaudeMd`, no `SendMessage`, a row each in the knob table of
  `guides/thoroughness.md` (singletons).
- **Exact names** (spell them exactly):
  - agents `readiness`, `test-prover`, `fact-checker`; command `/readiness`; guide
    `guides/readiness.md` (≤ 8,500 bytes, injected for the three by `hooks/role-context.json`);
    scripts `scripts/prover.cjs`, `scripts/tree-delta.sh`;
  - readiness file `.claude/runs/YYYY-MM-DD-readiness-<slug>.md`; its first fenced block is keyed
    `readiness:` (never `state:`);
  - status `READY | FINDINGS | BLOCKED`; checks `prover`, `facts`, `delta`; a check is
    `ran | skipped`; skip reasons `no Tests command`, `no prover recipe`, `measurement lock`,
    `baseline tests fail`, `no related repos`;
  - finding: `{id, check, severity, file, line, issue, evidence, state}`; ids `P<n>`, `F<n>`,
    `D<n>`; severity `major` for a surviving revert and for a `delta` finding, `minor` otherwise;
    notes (downstream consumers) are `{check: facts, kind: note}` and never block;
  - mutant result `killed | survived | not_run`; a test no mutant fails is `never-fails`;
  - fix label `FIX FROM READINESS`, with a `readiness_file` path;
  - `project.md` harness keys: `related_repos` (`[{"name", "path", "branch"}]`, default `null`),
    `prover` (`{"setup", "test_one"}`, default `null`), `readiness`
    (`{"max_iter": 2, "max_mutants": 20, "per_hunk": 3}`, default `null` = those values);
  - worktree `.claude/worktrees/prover-<id>/`, made with `git worktree add --detach`;
  - fetch: `git -C <path> -c core.hooksPath=/dev/null fetch origin <branch>`;
  - hunt reply field `set_aside: []` of `{file, line, what, why}`; cross-examination field
    `set_aside_rulings: []` of `{hunter, index, ruling: AGREE | PROMOTE, severity, reason}`;
  - case-file state field `branch: <name>`.

## Review Focus

1. **Uncommitted work includes new, untracked files.** `git diff` does not show them; the prover's
   worktree must contain them, or a mutant in a new file can never be killed. Pinned in Task 2.
2. **A mutant that does not apply, or a test command that hangs.** The run records `not_run` with
   the reason, or `killed` with `timed_out`, kills the whole process group, and leaves the
   worktree clean for the next mutant. Pinned in Task 2.
3. **A prover killed mid-run, or two sessions proving at once.** The next `open` removes only
   worktrees whose owner process is gone, and never one that is live. Pinned in Task 2.
4. **No case file for the branch, or its snapshot is gone.** Every changed code file is reported as
   unreviewed in one `delta` finding; nothing crashes. Pinned in Task 3.
5. **A related repo that is missing, not a git repo, or offline.** Its claims are `unverified`
   with the date of the copy read; the check is `ran`; the status is never `BLOCKED` for it.
   Pinned in Task 5.

---

### Task 1: Hunters report what they set aside

**Files:**
- Modify: `core/guides/adversarial-review.md` (§ Finding discipline, § Message shapes, § Procedure's cross-examination step), `core/agents/adversarial-reviewer.md`, `core/scripts/harness-check.sh` (§ 5f)

**Interfaces:**
- Produces: the two fields of Global Constraints, and this rule in the guide: a `PROMOTE` makes
  the entry a finding of the round, id continuing the promoter's sequence; its asserter is the
  promoter; the hunter that set it aside counts as ruling `FALSE_POSITIVE` with its `why`; the
  existing debate rules apply in the same round.

- [ ] **Step 1: Checks, red** (§ 5f): the hunt shape has `set_aside: []` with the four keys; the
  cross-examination shape has `set_aside_rulings: []` with `AGREE | PROMOTE`; the promotion rule's
  three clauses are in § Finding discipline; that section still warns about hypothetical edge
  cases and carries the sentence "An input an outside party can craft (a URL, a header, a
  payload) is a trigger."; `adversarial-reviewer.md` tells the hunter to list every suspected
  defect it decides not to report, and to rule on the others' lists.
- [ ] **Step 2:** Run § 5f. Expected: FAIL on each.
- [ ] **Step 3:** Edit the guide and the agent file. The orchestrator's cross-examination capsule
  carries each other hunter's `set_aside` list.
- [ ] **Step 4:** Whole check `ALL GREEN`; leak-check; commit
  `feat(harness): hunters list what they set aside, and the others rule on it` (one commit, so
  that Task 7 can revert it alone).

### Task 2: `scripts/prover.cjs` and the test prover

**Files:**
- Create: `core/scripts/prover.cjs`, `core/agents/test-prover.md`
- Modify: `project-template/project.md` (harness keys `prover`, `readiness`; a paragraph beside
  them with the workspace warning), `core/guides/thoroughness.md` (knob row), `core/scripts/harness-check.sh` (new § 5n "Readiness" after § 5m)

**Interfaces:**
- Produces, `prover.cjs` (every subcommand prints one JSON object and exits 0 unless the usage is
  wrong; it refuses a `--worktree` whose real path is not `<tree>/.claude/worktrees/prover-*`):
  - `open --tree <dir>` → `{"worktree", "id"}`. Removes stale `prover-*` worktrees whose recorded
    pid is dead, then `git worktree add --detach`, applies `git diff HEAD --binary`, copies every
    untracked, non-ignored file, records the owner pid and the clean state.
  - `run --worktree <dir> --cmd <command> [--timeout <seconds>]` →
    `{"exit", "seconds", "timed_out", "tail"}` (`tail` = the last 40 lines).
  - `try --worktree <dir> --patch <file> --cmd <command> --timeout <seconds>` → applies the
    patch, runs, restores, verifies the clean state →
    `{"applied", "result": "killed|survived|not_run", "reason", "exit", "seconds", "timed_out", "tail"}`.
    Exit ≠ 0 or a timeout is `killed`; a patch that does not apply, or that touches `.claude/` or
    a path outside the worktree, is `not_run`.
  - `close --worktree <dir>` → `{"removed": true}`.
- `test-prover.md` reply: status `RAN | SKIPPED | BLOCKED`, `baseline: {exit, seconds}`,
  `mutants: [{id, file, line, kind: revert|negate|constant|remove-call, result, tests_run, command}]`,
  `findings: []` (shape of Global Constraints), `worktree_removed: true`.

- [ ] **Step 1: § 5n, red.** Fixtures in a temp git repo with a two-function module, a test script
  that checks one of them, one tracked edit and one untracked new file:
  - `open`: the worktree holds the tracked edit and the untracked file; the main tree's
    `git status --porcelain` is unchanged; `git branch --list` is unchanged (detached);
  - `try` with a patch breaking the tested function → `killed`; breaking the untested one →
    `survived`; a patch for a missing file → `not_run`; a patch touching `../x` or `.claude/y` →
    `not_run`, nothing written; after each, the worktree equals its clean state;
  - `--cmd 'sleep 30' --timeout 1` → `killed` with `timed_out: true`, and no `sleep` process left;
  - a `prover-dead/` worktree with a dead pid is removed by the next `open`; one with a live pid
    is kept (Review Focus 3);
  - `close` removes the worktree and `git worktree list` no longer names it;
  - a `--worktree` pointing at the main tree is refused by every subcommand;
  - `test-prover.md`: tools are exactly `Read, Grep, Glob, Bash`; no `omitClaudeMd`; it names
    `prover.cjs` for every worktree action, the revert-first order, the two limits, the three
    skip reasons, and that removing its own worktree is its job; the knob table has its row.
- [ ] **Step 2:** Run § 5n. Expected: FAIL throughout.
- [ ] **Step 3:** Implement `prover.cjs`; write `test-prover.md` (procedure of design § 2: baseline,
  mutants per changed non-test hunk with the revert first, `never-fails` per new or changed test,
  timeout = 3 × the baseline's seconds, always `close`); template keys and paragraph; knob row.
- [ ] **Step 4:** § 5n PASS, whole check `ALL GREEN`.
- [ ] **Step 5: Real run.** In the throwaway install, with a tiny Node package (one function, one
  test that asserts nothing about a second function, `prover.setup` = `true`): a fresh
  `claude -p` dispatches `test-prover`. Expected reply: the second function's revert `survived`
  as a `major` finding, `worktree_removed: true`, and no `prover-*` folder left.
- [ ] **Step 6:** leak-check; commit `feat(harness): test prover runs mutants in a throwaway worktree`.

### Task 3: The readiness agent, its file and `/readiness --no-fix`

**Files:**
- Create: `core/agents/readiness.md`, `core/guides/readiness.md`, `core/commands/readiness.md`, `core/scripts/tree-delta.sh`
- Modify: `core/hooks/role-context.json`, `core/guides/adversarial-review.md` (§ Case file: `branch:`), `core/commands/adversarial-review.md`, `core/commands/feature-flow.md` and `core/guides/ai-workflow.md` § Resume (a file without a `state:` block is never a run), `core/guides/thoroughness.md` (knob row), `core/scripts/harness-check.sh` (§ 5f, § 5g, § 5m, § 5n)

**Interfaces:**
- Consumes: `test-prover`'s reply (Task 2).
- Produces:
  - `tree-delta.sh <base> <snapshot dir>` → one `<kind>\t<path>` line per file whose patch differs
    from `<snapshot dir>/files/<path>.patch`, or that the snapshot lacks; `<kind>` is `code`,
    `test` or `doc`. A missing snapshot dir prints `# no snapshot` first and lists every changed
    file. Exit 0.
  - the readiness file and status block of Global Constraints; `dispatched: <n>` in the block;
  - map entries `readiness`, `test-prover` → `["guides/readiness.md"]` (and `fact-checker` in Task 5);
  - `/readiness [--base=<ref>] [--no-fix]`: resolves the base as `/adversarial-review` does, and
    dispatches `readiness` with `mode: standalone`. This task implements `--no-fix` only; without
    the flag it says fixes arrive in Task 4 and behaves as `--no-fix`.

- [ ] **Step 1: Checks, red.** § 5n: `tree-delta.sh` fixtures (a file edited since the snapshot is
  listed with the right kind; an untouched one is not; a new file is; no snapshot →
  `# no snapshot` and everything; kinds for `src/a.ts`, `src/a.test.ts`, `tests/b.py`,
  `X.Tests/C.cs`, `docs/d.md`, `README.md`); `readiness.md` tools are exactly
  `Read, Grep, Glob, Bash, Write, Agent`; the guide is ≤ 8,500 bytes and holds the readiness
  block, the status block, the finding shape and the re-check rule; the map entries; the knob
  row. § 5f: the case-file state block has `branch:`. § 5g: `--resume` with a newest file that is
  a readiness file takes the older run document (fixture).
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement. `readiness.md` follows design § 1: find the newest case file with
  this `branch:`, run `tree-delta.sh` against its last round's snapshot, one `delta` finding
  (`major`) listing the `code` files; dispatch `test-prover` (and, from Task 5, `fact-checker`)
  in one message; write the file; end with the status block and the readiness note. It passes
  `source_tree` on. It dispatches no hunter and edits no product file.
- [ ] **Step 4:** Whole check `ALL GREEN`.
- [ ] **Step 5: Real run.** Throwaway install, the Task 2 package, one extra code edit and no case
  file: fresh `claude -p "/readiness --no-fix"`. Expected: a readiness file whose block is keyed
  `readiness:`, check `delta` `ran` with one finding naming the edited file (Review Focus 4),
  check `prover` `ran`, status `FINDINGS`, a readiness note; the injected guide's separator line
  in the agent's first request.
- [ ] **Step 6:** leak-check; commit `feat(harness): readiness agent checks the final tree`.

### Task 4: The fix loop

**Files:**
- Modify: `core/guides/ai-workflow.md` (§ Procedure: step Readiness between Gate and Finish; § Bug mode the same; the state block's `step` values gain `readiness`), `core/commands/feature-flow.md`, `core/commands/fix-bug.md`, `core/commands/readiness.md`, `core/agents/readiness.md`, `core/agents/coder.md` (the `FIX FROM READINESS` input), `core/guides/readiness.md`, `core/scripts/harness-check.sh` (§ 5, § 5g, § 5k, § 5n)

**Interfaces:**
- Consumes: the status block and finding shape (Task 3).
- Produces: flow rules, in the guide:
  - `FINDINGS` → the lead resumes Coder with `FIX FROM READINESS` and the `readiness_file`, then
    resumes `readiness` with `fixed: [ids]`; at most `readiness.max_iter` rounds;
  - a `delta` finding → one gate round with those files as `delta:`, `gate_iter++`;
  - a fix that touched only tests and docs raises no `delta` finding;
  - at the cap the flow ends with its usual status and lists the open findings in the recap;
  - standalone with fixes: `readiness` dispatches a fresh `coder` in findings-only mode itself,
    re-checks, same cap; a `delta` finding is reported with the command that reviews it.

- [ ] **Step 1: Checks, red:** the two procedures name the Readiness step in order; the four flow
  rules and the standalone rule are in `guides/readiness.md`; `coder.md` lists
  `FIX FROM READINESS` beside `FIX FROM ADVERSARIAL REVIEW`; `step:` enums include `readiness`
  everywhere § 5g and § 5k pin them; the agent ceiling counts `dispatched` from the readiness
  block.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Whole check `ALL GREEN`.
- [ ] **Step 5: Real run.** Throwaway install: fresh `claude -p "/readiness"` on the Task 3 fixture.
  Expected: Coder adds a test for the untested function, the re-check kills the revert, the
  `delta` finding stays open with the review command named, final status `FINDINGS` with only
  `D1` open.
- [ ] **Step 6:** leak-check; commit `feat(harness): flows end with a readiness step and its fix loop`.

### Task 5: The fact checker and related repos

**Files:**
- Create: `core/agents/fact-checker.md`
- Modify: `core/agents/readiness.md` (fetch, dispatch), `core/hooks/review-bash-gate.sh`, `core/hooks/role-context.json`, `project-template/project.md` (`related_repos`), `core/guides/readiness.md`, `core/guides/thoroughness.md`, `core/scripts/harness-check.sh` (§ 2i, § 5n)

**Interfaces:**
- Produces: `fact-checker` reply: status `RAN | SKIPPED`, `claims: [{file, line, claim, about: this|<repo name>, verdict: true|false|stale|unverified, fact, read_at, label}]`,
  `findings: []`, `notes: []`. In the Bash gate, `fact-checker` is a gated type that may also
  run read-only git with `-C <path>` when `<path>` is a `related_repos` path.

- [ ] **Step 1: Checks, red.** § 2i matrix for `fact-checker`: `git log`, `git show HEAD:x`,
  `git -C <related> show origin/main:x` allowed; `git fetch`, `git -C <related> fetch`,
  `git -C <unlisted> show …`, `git -C <related> checkout x`, any non-git command denied. § 5n:
  the agent's tools; `readiness.md` runs the exact fetch line once per related repo and passes
  each repo's result on; a repo whose path is missing or whose fetch fails is passed as
  `unverified` with the date of `origin/<branch>` (Review Focus 5); the map entry; the template
  key; the knob row.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement (design § 3).
- [ ] **Step 4:** Whole check `ALL GREEN`.
- [ ] **Step 5: Real run.** Throwaway install plus a second throwaway repo as its `related_repos`
  entry, with a bare repo as that one's `origin`; the diff adds a doc line stating a path that
  the related repo's newest `origin` commit removed. Fresh `claude -p "/readiness --no-fix"`.
  Expected: one `F` finding with verdict `stale` and the commit read; then with the path of the
  related repo broken: `unverified`, check `ran`, no `BLOCKED`.
- [ ] **Step 6:** leak-check; commit `feat(harness): fact checker verifies what the diff's docs claim`.

### Task 6: Index and docs

**Files:**
- Modify: `core/CLAUDE.md` (agents and commands table, guides table), `core/guides/harness-maintenance.md` (§ Role context: the three new map roles), `README.md`, `core/scripts/harness-check.sh` (the `CLAUDE.md` ceiling → 7,000; rows pinned)

- [ ] **Step 1: Checks, red:** the three agents, `/readiness` and `guides/readiness.md` appear in
  the `CLAUDE.md` tables; the ceiling check reads 7000.
- [ ] **Step 2:** Run; FAIL. **Step 3:** add the rows, as short as the neighbours.
- [ ] **Step 4:** Whole check `ALL GREEN`; leak-check; commit
  `docs(harness): index the readiness agents; CLAUDE.md ceiling 6,500 → 7,000 for the new rows`.

### Task 7: Acceptance (owner's go: it costs review runs)

Cases: memory note `readiness-reference-cases`. Every replay runs in a throwaway clone with its
remote removed, as on 2026-12-09; nothing in a real project changes.

- [ ] **Step 1 (design Acceptance 1):** the prover on the named requests' trees whose tests run
  locally. Count the reviewer's mutation-backed points it reports. Target: at least 6 of 8.
- [ ] **Step 2 (Acceptance 2):** the suppressed-defect case at its hunted commit, `standard`
  preset, once with `main`'s harness and once with this branch's. Pass: the new run surfaces the
  defect (a finding or a promoted set-aside entry) and reports no fewer other findings. Fail:
  `git revert` Task 1's commit and report.
- [ ] **Step 3 (Acceptance 3):** the fact checker on the stale docs commits.
- [ ] **Step 3b (Acceptance 5):** one fixture `/feature-flow --auto` run in a throwaway install
  (a two-line feature on the Task 2 package): it reaches the Readiness step and its recap
  carries the readiness note.
- [ ] **Step 4:** `python3 -I scripts/dispatch-load.py` for the three agents; record the numbers
  and the three results in `docs/2026-12-10-readiness-evidence/acceptance.md` (agent names and
  counts only); mark the design implemented; commit.
- [ ] **Step 5:** Whole-branch review, then the owner decides on the merge.

### Task 8: Roll-out (owner's go per project)

- [ ] Per project: `install.sh --update`, `--doctor`; the owner fills `prover` and `related_repos`
  in `project.md`. Nothing is committed in a project without the owner's review.
