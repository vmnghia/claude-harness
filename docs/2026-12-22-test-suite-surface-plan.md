# Test-suite surface: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a project whose only surface is a red test suite, with generated tracked files and sibling
repos, adopts the harness through `project.md` and its own files.

**Architecture:**
- The mechanics are scripts: `review-tree.sh` owns "the change under review", `test-verdict.cjs`
  judges the Tests command, `prover.cjs` gains a container for siblings.
- Scripts find `project.md` from their own location, so they work on a tree without `.claude/`.
- The red test is a new branch of bug mode in `guides/ai-workflow.md`; agents get only the lines they act on.

**Tech Stack:** Markdown agents and guides; Node ≥18 CommonJS (`.cjs`), no dependency; bash 3.2-safe scripts.

**Spec:** [2026-12-22-test-suite-surface-design.md](./2026-12-22-test-suite-surface-design.md)
(approved 2026-12-22). Executors read it; its tables are the requirements and are not repeated here.

## Global Constraints

- **Branch:** `feat/test-suite-surface`, created on the owner's go. Never commit on `main`. Never
  push. `git switch` / `git restore`, never `git checkout`.
- **Commits:** conventional subjects; the message ends with the `Co-Authored-By:` line only, no session link.
- **Public repo:** no project name, path, ticket or person. `bash scripts/leak-check.sh` prints
  `clean` before every commit.
- **Do not touch** the adopter's repo or any sibling. Real-project runs use scratch clones.
- **No key set → no change:** every existing check stays green. A check that pins text this plan
  moves is updated in the same commit, and the commit message says so.
- **Size limits (harness-check enforces them):** `load: always` rules total 42,390 of 42,400 bytes;
  `guides/readiness.md` 8,500 of 8,500 (do not edit); `agents/test-prover.md` 18,193 of 18,200;
  `guides/team-contract.md` 7,501 of 8,500; `core/CLAUDE.md` 6,745 of 7,000. Raise none: trim.
- **Red first:** each new check is seen to FAIL before the change that makes it pass.
- **Fast loop:** `bash core/scripts/harness-check-surface.sh` (Task 1), seconds.
- **Full check:** `bash core/scripts/harness-check.sh`, over 6 minutes, as a background command with
  no timeout, before each commit. Expected last line: `harness-check: ALL GREEN`.
- **Agent files load at session start:** test agent changes in a fresh `claude -p`, in a throwaway install.
- **Exact names:** scripts `scripts/review-tree.sh`, `scripts/test-verdict.cjs`,
  `scripts/harness-check-surface.sh`, `hooks/lib/review-paths.cjs`; `project.md` keys
  `generated_paths`, `test_paths`, `known_failures` `{file, failed, summary, total, min_total,
  broken}`, `prover.siblings`, each `null` or absent by default; index column `Red run` with
  `drive | test`; state fields `red_snapshot`, `red_files`, `red_test_fix`; Coder's `red_tests` and
  `test_result: red`; message label `RED TEST`; environment variable `PROVER_TREE`.

## Review Focus

1. **`project.md` whose JSON block does not parse.** `project-config.cjs` prints nothing, which reads
   as "no key". The new scripts must stop with an error instead. Pinned in Tasks 2 and 3.
2. **Test output with colour codes or CRLF line ends.** Patterns still match. Pinned in Task 3.
3. **A generated file that is new, renamed or deleted, or whose path has spaces.** Excluded and
   listed by `excluded` all the same. Pinned in Task 2.
4. **`close` or the stale sweep when a sibling's copy holds a symlink out of the container.** The
   link goes, its target stays. Pinned in Task 4.
5. **An update in the middle of a review.** The old case file's `tree` and snapshot still compare
   equal. Pinned in Task 2.

---

### Task 1: The small fixes (parts 5 to 8) and the fast check file

**Files:**
- Create: `core/scripts/harness-check-surface.sh`
- Modify: `core/scripts/harness-check.sh` (new `== 5o. Test-suite surface (2026-12-22) ==` before § 6),
  `core/hooks/lock-gate.sh:28`, `install.sh:278`, `core/rules/delegation.md:102-104`,
  `core/agents/planner.md:69`, `core/guides/ai-workflow.md:91-95`,
  `core/guides/harness-maintenance.md` § Packs, `project-template/project.md` (`heavy_commands` bullet)

**Interfaces:**
- Produces: `harness-check-surface.sh`. § 5o runs it with `.` (source), so `ok`, `fail`, `check`,
  `FAILS`, `H`, `ROOT` are the caller's. Run directly, it defines them itself as
  `harness-check.sh:9-24` does, and ends with `surface: ALL GREEN` (0) or `surface: <n> FAILURE(S)`
  (1). Later tasks add their checks here.

- [ ] **Step 1: create the file and § 5o**, then add the failing checks:
  - with another session's lock, each of these gets `ask`: `dotnet build X.sln`,
    `dotnet test --no-build`, `go test ./...`, `cargo build --release`, `./gradlew assemble`,
    `mvn -q verify`, `pytest tests`, `python -m pytest`, `pip install -r r.txt`, `uv sync`; and each
    of these gets no output: `dotnet --version`, `go env`, `cargo --version`, `cat pytest.ini`,
    `ls gradle`, `npm test`;
  - doctor: in a throwaway install whose `project/checks.sh` prints one `  FAIL  zz-surface` line and
    then ten `  PASS  p` lines, `--doctor` output contains `FAIL  zz-surface` once and still ends
    with `harness-check: 1 FAILURE(S)`;
  - text: `delegation.md` contains `vendor/js-yaml.min.cjs` and not `node_modules/js-yaml`;
    `planner.md` contains `.claude/rules/**/*.md`; `ai-workflow.md` § Branch policy contains
    `shared_branches`; `harness-maintenance.md` contains `second .NET project`.

  The doctor check runs a whole harness-check. Give the throwaway install a stub
  `scripts/harness-check.sh` that prints those lines, so it stays fast.
- [ ] **Step 2:** `bash core/scripts/harness-check-surface.sh`. Expected: FAIL on each new check, except the "no output" ones.
- [ ] **Step 3: implement.**
  - `lock-gate.sh` `DEFAULT` gains regexes for exactly the commands in spec part 5. A tool with no
    subcommand (`mvn`, `mvnw`, `gradle`, `gradlew`, `pytest`, `tox`, `nox`) matches only in command
    position: at the start, or after `&&`, `;`, `|`, an environment assignment, `./` or `python -m`.
  - `install.sh`: capture harness-check's output; print its lines matching `^ *FAIL `, then its last
    3 lines, without printing a line twice. The exit code stays what it is today.
  - `harness-maintenance.md` § Packs, new last bullet: "**No .NET pack, by decision (2026-12-22).**
    One project uses it so far. When a second .NET project adopts the harness, compare the two
    projects' own rules, guides and checklist additions: what both need is the pack."
  - The branch-policy text: "if the current branch matches `shared_branches` (`project.md`; absent:
    `git-guard.sh`'s default list), warn and ask …".
- [ ] **Step 4:** fast loop → `surface: ALL GREEN`. Full check → `ALL GREEN`.
- [ ] **Step 5:** commit `fix(harness): non-JS heavy commands, the doctor shows FAIL lines, stale texts`.

### Task 2: `generated_paths` and `test_paths`, one home for the change under review (part 3)

**Files:**
- Create: `core/hooks/lib/review-paths.cjs`, `core/scripts/review-tree.sh`
- Modify: `core/scripts/tree-delta.sh`, `core/guides/adversarial-review.md` (steps "Before the first
  round" 2 and 3, § Hunt capsule, § Judge capsule, § The loop step 5, § Case file `tree`),
  `core/commands/adversarial-review.md` (Resume step 2), `core/agents/{readiness,test-prover,fact-checker,adversarial-reviewer,review-judge,reviewer}.md`,
  `core/guides/ai-workflow.md` (steps 5 and 8), `project-template/project.md`,
  `core/scripts/harness-check.sh` (lines 1794, 3481-3560, 3682, 3705, 3852, 3888), `core/scripts/harness-check-surface.sh`

**Interfaces:**
- `review-paths.cjs <pathspec | generated | test-regex>`: prints NUL-separated pathspecs
  (`:!.claude`, then `:(exclude,glob)<p>` each), the project's only, or one ERE matching
  `test_paths` (nothing without the key). It reads `<its own dir>/../../project.md`. A missing file,
  block or key is the default. Exit 2 with a message on JSON that does not parse, a value that is
  not a list of strings, or a path the spec rejects.
- `review-tree.sh [--tree <dir>] <subcommand>`: spec part 3's table, in the top folder of `<dir>`
  (default: the current one). `pathspec` prints shell-quoted words on one line, ready to paste into
  a `git diff` command. `excluded <base>` prints one path per line. Exit 2, printing nothing to
  stdout, when `review-paths.cjs` fails.

- [ ] **Step 1: failing checks.** Fixtures install the scripts into `<tmp>/.claude/`, so `project.md` is theirs.
  - **Same bytes as today:** before touching the guide, copy its current snapshot block and hash
    one-liner into the check file as `OLD_SNAP` and `OLD_HASH`. On a repo with an edit, a rename, a
    deletion, a binary file, an untracked file and a path with spaces, and no key set:
    `diff -r <old snapshot> <new snapshot>` is empty and both hashes are equal.
  - With `"generated_paths": ["docs/api.xml", "gen dir/**"]`: an edit, a new file, a deletion and a
    rename under them are absent from `diff`, `untracked`, `snapshot` and `tree-delta.sh`, do not
    change `hash`, and are all listed by `excluded`.
  - `pathspec` prints `':!.claude' ':(exclude,glob)docs/api.xml' ':(exclude,glob)gen dir/**'`;
    `pathspec --generated` prints only the last two, and an empty line without the key.
  - `/abs`, `a/../b`, `:x`, `!x`, `*`, `**`, `**/*.cs`, a string instead of a list, and a JSON block
    that does not parse: `review-tree.sh diff` and `tree-delta.sh` each exit 2 with empty stdout.
  - `"test_paths": ["Api.UnitTests/**"]`: `tree-delta.sh` gives `test` for
    `Api.UnitTests/Helpers/Fake.cs` and `Api.UnitTests/Api.UnitTests.csproj`; without the key, `code`.
  - `review-bash-gate.sh` lets fact-checker run `git diff abc123 -- . ':!.claude' ':(exclude,glob)docs/api.xml'`.
  - No file under `core/agents`, `core/guides` or `core/commands` contains `':!.claude'`, except `fact-checker.md`.
- [ ] **Step 2:** fast loop. Expected: FAIL (the scripts do not exist).
- [ ] **Step 3: implement the two scripts and `tree-delta.sh`.** `snapshot` and `hash` run today's
  commands with the pathspec list in place of `':!.claude'`; the `snapshot` folder is absolute or
  relative to the caller's folder.
- [ ] **Step 4: move the callers.** Scripts are called as `<session root>/.claude/scripts/…`.
  - `adversarial-review.md`: the snapshot block becomes `review-tree.sh --tree <tree> snapshot "$BASE" "$D"`, the hash
    one-liner `review-tree.sh --tree <tree> hash "$BASE"`. The hunt and judge capsules gain
    `exclude: <review-tree.sh pathspec --generated, or none>`. "Before the first round" runs
    `excluded` and records the paths in the case file as `excluded:`.
  - `readiness.md` (agent) step 2 uses `diff --stat` and `untracked`; its note lists `excluded` with
    the spec's wording; the fact-checker brief gains `exclude:` (the full `pathspec`).
  - `fact-checker.md` step 1 uses the brief's `exclude:`, or `':!.claude'` without one.
  - `test-prover.md` step 4 uses `review-tree.sh --tree <worktree> diff --cached <base>`. Trim
    elsewhere in the file to stay within 18,200 bytes.
  - `adversarial-reviewer.md` and `review-judge.md` add the capsule's `exclude:` to `git diff`; `reviewer.md`
    takes it from the lead's brief (`ai-workflow.md` step 5). The recap (step 8) lists `excluded`.
  - The template documents both keys, with the `excluded` note.
- [ ] **Step 5:** update the pinned checks: `TDSNAP` becomes a `review-tree.sh snapshot` call; the pins
  at 1794, 3520 and 3682 check the script instead of the guide.
- [ ] **Step 6:** fast loop and full check green. Commit `feat(review): generated_paths and test_paths; review-tree.sh is the one home of the reviewed change`.

### Task 3: `test-verdict.cjs` (part 2)

**Files:**
- Create: `core/scripts/test-verdict.cjs`
- Modify: `core/agents/coder.md` (step 5), `core/guides/team-contract.md` § Unit tests,
  `core/guides/ai-workflow.md` step 8, `core/scripts/prover.cjs` (`open`), `project-template/project.md`, `core/scripts/harness-check-surface.sh`

**Interfaces:**
- `node .claude/scripts/test-verdict.cjs [--partial] [--log <file>] --cmd '<command>'`: runs
  `bash -c <command>` in the current folder, stdin closed. Prints the last 20 lines of the command's
  output, then the verdict block, so a caller that keeps only a tail sees the verdict:
  `known failures: <n>`, `new failures: <n>`, `RECORDED BUT NOT FAILING: <n>` (only when above 0),
  the names under each, and last `verdict: PASS` or `verdict: FAIL (<reason>)`. Exit 0, 1 or 2 as in the spec's table.
- `prover.cjs open` gains `--root <dir>`, default two folders above the script's own. It copies
  `project.md`, `project/`, `scripts/` and `hooks/lib/` from `<root>/.claude/`, each only when the
  worktree lacks it, after the clean state is recorded. A root without `.claude/project.md` copies nothing.

- [ ] **Step 1: failing checks**, each with a `--cmd` that `cat`s a fixture output and exits as named:

  | Case | Exit |
  |---|---|
  | exit 0, no failed name | 0 |
  | exit 1, 2 recorded names, summary 2, total 100 with `min_total` 90 | 0 |
  | the same plus one new name, summary 3 | 1, the name printed |
  | exit 0, but one unrecorded failed name | 1 |
  | recorded names only, and a line matching `broken` | 2 |
  | two projects: one prints 2 recorded failures and total 60, the other fails to compile; `min_total` 90; once with and once without a `broken` line | 2, 2 |
  | summary 3, only 2 names matched | 2 |
  | exit 1, no summary line | 2 |
  | the command kills itself with SIGKILL | 2 |
  | a missing key, a missing names file, a missing field, an invalid regex, a JSON block that does not parse | 2, naming it |
  | recorded names with colour codes and CRLF | 0 |
  | one recorded name absent from the output | 0, `RECORDED BUT NOT FAILING: 1` |
  | the same with `--partial` and total 3 | 0, no such line |

  Prover: on a tree that ignores `.claude/`, with a `--root` holding a `known_failures` project,
  `open` then `run --cmd 'node .claude/scripts/test-verdict.cjs --cmd …'` exits 0; `try` afterwards
  still reports `clean: true`; the owner's tree is unchanged.
- [ ] **Step 2:** fast loop → FAIL.
- [ ] **Step 3: implement.** When a new name and a broken run occur together, exit 1 and print both reasons.
  Regexes run per line, after removing ANSI codes and a trailing CR.
- [ ] **Step 4: text.**
  - `coder.md` step 5: the exit code is the verdict; one re-run when only new names failed, and a
    pass then means `test_result: pass` with the flaky test in `notes`; the `RECORDED BUT NOT FAILING` lines go into `notes`; never edit the names file.
  - `team-contract.md` § Unit tests: "the Tests command's exit code is the verdict", and "a `.claude/…`
    path in a `project.md` command is the session root's: call it by absolute path when your source tree has none".
  - `ai-workflow.md` step 8: the recap lists both kinds of note.
  - The template: the key, a worked example, how to choose `min_total`, and the spec's "Not covered" list.
- [ ] **Step 5:** fast loop and full check green. Commit `feat(tests): test-verdict.cjs judges a suite with known failures`.

### Task 4: `prover.siblings` (part 4)

**Files:**
- Modify: `core/scripts/prover.cjs` (header, `resolveWorktree`, `removeStale`, `removeDir`, `open`, `exec`, `close`),
  `core/agents/test-prover.md` (only if a sentence becomes false), `project-template/project.md`, `core/scripts/harness-check-surface.sh`

**Interfaces:**
- `open` reads `prover.siblings` from `<root>/.claude/project.md`. Let `A` be the deepest common
  folder of the root and every sibling, by real path. The container is
  `<tree>/.claude/worktrees/prover-<id>`, the worktree `<container>/<root relative to A>`, a sibling's
  copy `<container>/<sibling relative to A>`. Without siblings the container **is** the worktree, as today.
- `open` prints `siblings: [{path, files, bytes}]` when there are any. The record and the marker gain `container`.
- `exec` sets `PROVER_TREE` to the tree's real path.
- `resolveWorktree(arg)` returns `{wt, tree, container}`. Everything that took the id from the
  worktree's folder name takes it from the container's.

- [ ] **Step 1: failing checks**, on `<tmp>/g1/project`, `g1/lib-a`, `g2/lib-b`, where `lib-a` reads
  `../../g2/lib-b/x` and the project's test reads `../lib-a/y`:
  - `open`, `run`, one `try` killed, one survived, `close`; then no container, no marker, no registered worktree;
  - an uncommitted edit and an untracked file in `lib-a` are in the copy; an ignored `obj/` is not;
  - a sha256 of every file, and `git status --porcelain`, of the project and both siblings are the same before and after the whole sequence;
  - `--tree` a linked worktree elsewhere, with `--root` the project: the same run passes;
  - refused with exit 2 and nothing written: a sibling that is missing, not a repo's top, inside the
    tree, containing it, or sharing only `/` with it;
  - `open` killed after the copy and before the record: the next `open`, once its owner is gone,
    removes the container. A container with neither marker nor record stays;
  - a copied symlink that points out of the container: after `close` the link is gone and its target unchanged;
  - `close` on a folder inside a container that is not the recorded worktree: exit 2;
  - `PROVER_TREE` in a `run` is the tree's path, with and without siblings.
- [ ] **Step 2:** fast loop → FAIL.
- [ ] **Step 3: implement.** Check every sibling before `mkdir`. Write the marker, with `container`, before the first copy.
  Reuse `copyUntracked`'s file handling for `git ls-files --cached --others --exclude-standard`.
  `removeDir` still deletes only a real folder named `prover-<8 hex>` directly in the worktrees folder.
- [ ] **Step 4: template.** The key; that it must include siblings of siblings; `$PROVER_TREE` in place of
  `../../..` in `setup`; the two limits from the spec (upward searches, writes into a copy).
- [ ] **Step 5:** fast loop, then the full check: every § 5n prover check passes without being edited.
  Commit `feat(prover): sibling repos copied into a private container`.
- [ ] **Step 6: real run**, on a scratch clone of the adopter and its 5 siblings, each at its relative position:
  the Tests command wrapped in `test-verdict.cjs` passes in the container; one mutant is killed, one
  survives; `git status` in the six real repos is clean before and after. Record the timings in the spec's Evidence.

### Task 5: The red test (part 1)

**Files:**
- Modify: `core/guides/ai-workflow.md` (state block, § Resume, § Bug mode B2, B4, B5, B6, branch
  gate, B7, § Tool boundaries), `core/commands/fix-bug.md`, `core/guides/team-contract.md`,
  `core/agents/{coder,tester,planner,incident-investigator}.md`, `core/guides/harness-maintenance.md` § Surfaces,
  `core/rules/{bug-fixes,verification}.md`, `core/templates/spec-template.md`, `core/scripts/harness-check-surface.sh`

**Interfaces:**
- Consumes: `review-tree.sh snapshot`, `tree-delta.sh`, `test_paths` (Task 2).
- Produces: the fields and labels in Global Constraints.

- [ ] **Step 1: failing text checks**, one per rule, reading the section named:
  - § Bug mode: `RED TEST`, `red_snapshot`, `red_files`, `red_test_fix`; "Coder is never resumed
    while `repro: pending`" now names its exception; every row of the spec's "When it is not red" table; `--auto` ends
    `NEEDS_OWNER` for a needed production seam and for an edited red file;
  - § Resume: `red` with `red_snapshot` goes to B6b;
  - `fix-bug.md`: the branch gate comes before the red test on a `Red run: test` surface; its two
    "never resume Coder before…" sentences carry the exception;
  - `coder.md`: writes only tests under `RED TEST`; `red_tests`; `test_result: red`; asks before
    editing a file in `red_files`; says `BLOCKED` for a missing seam;
  - `tester.md`: a compile error, skip or missing test is `not_executable`; may run its testing
    guide's commands; the dev-server step only where the surface has one;
  - `incident-investigator.md`: no repro-driver on such a surface, `repro: not_run`;
  - `harness-maintenance.md`: the `Red run` column and its two values;
  - `team-contract.md`: `red` in Coder's `test_result` values and the new Tester sentence; no
    "only drives the running app".
- [ ] **Step 2:** fast loop → FAIL.
- [ ] **Step 3: write the text** from spec part 1. A bug run with no `Red run: test` scenario reads
  as before: B5 and B6 in one message, the branch gate after Red. `bug-fixes.md` must not push the
  always-loaded total over its limit: Task 1 frees some bytes in `delegation.md`; trim in
  `bug-fixes.md` for the rest.
- [ ] **Step 4:** fast loop and full check green (update the § 5k pins that quote moved sentences).
  Commit `feat(fix-bug): the red run can be a new failing test`.

### Task 6: Acceptance runs (owner's go: they cost agent runs)

**Files:** Create `docs/2026-12-22-test-suite-surface-evidence/acceptance.md`; modify the spec's Status line.

- [ ] **Step 1:** in the scratchpad, clone the adopter and its siblings, run `install.sh` on the clone, and
  write its keys, testing guide row and names file. Plant a one-line bug that no test catches.
- [ ] **Step 2:** `/fix-bug --spec=… --max-gate-iter=1` in a fresh `claude -p`. Expected in the run
  document: `RED TEST`, a delta of test files only, `REPRODUCED` with the scenario's message,
  `red_files`, then Tester `PASS` on the same tests.
- [ ] **Step 3:** two shorter runs that stop after B6, each starting from a hand-written run
  document: Coder's reply also touched code → sent back once; the red test does not compile →
  `red_test_fix: yes` and a second B6b.
- [ ] **Step 4:** a browser-surface bug spec up to B6 on a fixture project: B5 and B6 still go out in one message.
- [ ] **Step 5:** record results, costs and anything not observed. Commit. Report per item to the
  owner: what changed, what was not done and why, and what a project writes. No roll-out and no push without a separate go.
