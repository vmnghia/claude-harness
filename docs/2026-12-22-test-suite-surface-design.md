# A project whose only surface is its test suite

Status: approved by the owner 2026-12-22. The owner picked option A for parts 1 to 4 and
agreed parts 5 to 8 the same day. A fresh reader checked the draft against the code; its seven
questions are settled below (§ Calls made after the check). Built on `feat/test-suite-surface`; the acceptance runs passed ([evidence](./2026-12-22-test-suite-surface-evidence/acceptance.md)). Paths start with `core/`, `project-template/`
or `docs/`; an installed project sees `core/` as `.claude/`.

## Intent

A project should be able to adopt the harness through `project.md` and its own project files when
its only surface is a test suite, its suite is red before any change, its build rewrites a tracked
file, and its build needs sibling repos. Today each of these needs its own workaround.

**Non-goals.** A .NET pack. Fixing any project's failing tests. Changing anything for a project
that sets none of the new keys. Running a flow without a browser *and* without a test suite.

**Failure even if it works:** a fix that goes ahead on a red run nobody saw; a new failure hidden
by the baseline; a real change hidden by an exclude; a prover that writes in the owner's repos.

## Evidence

"The adopter" is the first .NET project: an API with an xUnit suite, no dev server, core only.

| Fact | Label |
|---|---|
| Its suite has 5 failures before any change, 1845 tests (6 without its local Redis) | measured by its session; the 5 seen again here |
| One recompile adds 417 lines to a tracked XML file | measured by its session |
| It ignores all of `.claude/`, so a git worktree of it holds no harness file | measured 2026-12-22 |
| One sibling copied next to a prover worktree does not build: that sibling references three more, two folders up | measured 2026-12-22 |
| A private container with all 5 siblings at their relative positions builds and tests: 46.7 s cold, 18.7 s after touching a source, about 10 MB of sibling source, the 5 known failures | measured 2026-12-22 by hand, not through `prover.cjs`; the container sat in a scratch clone's `.claude/worktrees/` |
| `git status` was clean in all six real repos afterwards | measured, same run |
| The same through the built `prover.cjs` and `test-verdict.cjs`, on scratch clones with `.claude/` ignored: `open` 0.3 s, the wrapped suite passes in 41 to 64 s cold (5 known failures, 0 new), a mutant on a tested line killed in 16 s, one on an untested line survives in 19 s, nothing left after `close`, the real repos' `git status` unchanged | measured 2026-12-22, twice |
| The second of those two runs also failed one test that passed in the first | measured once; the cause is not diagnosed, a flaky test is the likely reading |
| `review-bash-gate.sh` already lets fact-checker pass extra `':(exclude,glob)…'` arguments | measured 2026-12-22 |
| Every claim below about how agents behave today | read from the files; no flow was run on such a project |

## Approaches

| Part | Picked | Not picked, and why |
|---|---|---|
| 1. Red run | Coder writes the test alone, Tester runs it red | Tester writes it: Tester would stop being read-only on source |
| 2. Red baseline | a core script judges the Tests command | only an exit-code contract: every project writes the same script again |
| 3. Generated files | one key, one script that every place calls | one key, separate snippets: they drift apart |
| 4. Siblings | copies in a private container | a configurable root: the siblings' build outputs would be shared with the owner's builds |

**YAGNI, named.** Parts 2 and 4 add core code for one adopter so far. The owner accepted that.
Part 4 is the one to drop first if the work has to shrink; nothing else depends on it.

## Part 1. The red run is a new test

**Declaring it.** A testing guide's row in an index (`rules/project/guides-index.md` or a pack
index) may have a `Red run` column: `drive` (or no value, as today) or `test`. `test` means: on
this surface a bug is shown by a failing test, which usually has to be written first. Any other
value stops the run with a message that names the row. The guide itself says how to run one test and
how to read its result.

**Which surface a bug is on.** The one the user was on, when it has a testing guide. When it has none
and an index lists a guide with `Red run: test`, investigator and Planner use that guide's surface and
write which user surface it stands for (`surface: xunit`, `stands for: http`). Of several such guides,
the one whose guide says it covers the affected code; still unclear, Planner's usual open question.
No such guide: as today.

**Research.** For a surface with `Red run: test`, incident-investigator dispatches no repro-driver.
It reports `repro: not_run` with the seam and the observation a failing test should pin. In B2 that
is not a question for the owner: it stays `repro: pending` for Red. repro-driver does not change.

**The spec.** Planner names, in each `repro: yes` scenario, the tests to be written and the failure
message `expected (unfixed)` should show.

**Bug mode, when at least one `repro: yes` scenario has such a surface.** B5 and B6 no longer go out together:

1. **B5, spec review**, and its fixes. The test is written from the final spec.
2. **Branch gate.** It moves here, because the next step edits source.
3. **B6a, write the test.** The lead takes a snapshot (part 3's script), records its path as
   `red_snapshot`, and resumes Coder with `RED TEST: write the tests the repro scenarios name,
   and any other new test the spec puts in the same files; no fix`. Step 5 freezes whole files, so each
   is complete before that; the others may pass or fail, only the repro tests decide red, and a test
   that needs code the fix adds goes in another file, in B7. This is the one resume allowed while
   `repro: pending`. Coder builds, runs the tests, and
   replies with `red_tests: [{path, name, message}]` and `test_result: red`, a new value allowed
   only here.
   The lead runs `tree-delta.sh` against the snapshot. Any `code` line → Coder is sent back once
   (`red_sent_back`) to take product code out; a helper, fixture or test-project file the test needs
   stays, and Coder replies `BLOCKED` naming it. That, or a second `code` line → final `BLOCKED`: the
   owner adds a test file's folder to `test_paths`, or a file a build rewrites to `generated_paths`,
   and resumes.
4. **B6b, red check.** Tester runs the named tests as its testing guide says. `reproduced` needs the
   test to run and fail with the scenario's `expected (unfixed)`. A compile error, a skipped test or
   a missing test is `not_executable`, never red.
5. The lead records the sha256 of every `test` file the delta lists (tests, helpers, fixtures), and of
   the file of every test the `repro: yes` scenarios name (Coder's `red_tests[].path`), as
   `red_files` in the state block. The second half covers a test that was in the tree before the
   snapshot: no delta lists it, and Coder could weaken it in B7 unseen. `repro: REPRODUCED`, then B7.

**When it is not red:**

| Tester's result | Next |
|---|---|
| `not_executable`, the test is at fault (does not compile, skipped, missing, misnamed) | Coder repairs the test once (`red_test_fix: yes`), then B6b again. A second time counts as `not_reproduced` |
| `not_executable`, the scenario is at fault | today's rule: the spec is fixed once (`red_refix`), then B6a and B6b again |
| `NOT_REPRODUCED` | today's choices for the owner: widen, proceed, or stop |
| a failure of the run (a guide check failed, a service is down) | final `BLOCKED` naming it, no repair spent; `--resume` runs B6b again |

- **B6a again** (after a spec fix or a widening): Coder revises the test already in the tree. The
  first `red_snapshot` is kept, so the check still covers everything written since.
- **`--resume` at `step: red`:** with `red_snapshot` set and test files in the delta, go to B6b;
  otherwise start B6a. With `repro` settled, B7; a `REPRODUCED` run without
  `red_files` first runs the check and completes them.
- **The owner proceeds without red:** the same question asks whether to keep the unproven test.
  Kept, it is an ordinary test that Coder may change; the recap says it was never seen red.

**What counts as a test file.** `tree-delta.sh` answers `code` when unsure, so a helper or a project
file in a test folder it does not know would be refused. A new optional key, `"test_paths":
["Api.UnitTests/**"]`, lists globs it then classes as `test`. Readiness's delta check uses the same
answer.

Scenarios on a `drive` surface in the same spec are driven in B6b too.

**If the test cannot compile without a new production seam**, Coder replies `BLOCKED` naming the
seam. The owner chooses: waive the repro, or change the spec to name another seam that exists; the
new seam itself is product code and waits for the red run. `--auto` ends `NEEDS_OWNER`.

**The test stays what was seen red.** In B7 Coder does not edit a file in `red_files`. If it must, it
asks first (a blocking `QUESTION`). The lead compares the sums before each Tester resume and before
the final block. A difference goes to the owner, who accepts the changed test or has the edit
undone, recorded as a `DECISION`; `--auto` ends `NEEDS_OWNER`. No agent re-proves it red
automatically: that would need the exact unfixed tree rebuilt. Where a prover recipe exists,
readiness still reverts the fix and reports a test that no longer notices.

**Wording.**
- `team-contract.md` § Unit tests: Tester "exercises each scenario on its surface, as the testing
  guide says: the running app, or the test suite where that is the project's surface". Coder's own
  test run never replaces Tester's.
- `tester.md`: the dev-server step applies only to a surface that has one. Tester may run the
  commands its testing guide names. `ai-workflow.md` § Tool boundaries says the same.
- `bug-fixes.md`: the failing test is the one edit allowed before the repro is confirmed.
- `verification.md`: "exercise the running app" gains the same surface wording.

`--no-test` and `/feature-flow` do not change.

## Part 2. A suite with known failures

**Contract:** the exit code of the Tests command is the verdict. Coder, Tester and the prover
already use it that way, so the script goes **into the Tests command** and no agent needs a second
rule.

`core/scripts/test-verdict.cjs [--partial] [--log <file>] --cmd '<the real test command>'` reads
`known_failures`. For `--cmd 'dotnet test --logger "console;verbosity=normal"'` (plain `dotnet test`
prints its counts in another form, which these regexes do not match, so every run would exit 2):

```json
"known_failures": {
  "file": ".claude/project/known-failures.txt",
  "failed": "^  Failed (.+) \\[[^\\]]*\\]$",
  "summary": "^ *Failed: *(\\d+)",
  "total": "^ *Total tests: *(\\d+)",
  "min_total": 1800,
  "broken": "error (CS|MSB)\\d+|Test Run Aborted"
}
```

- `file`: one test name per line, `#` comments allowed.
- `failed`: a regex applied to each output line; group 1 is a failed test's name.
- `summary`: a regex whose group 1 is the runner's own count of failures; several matches are added up.
- `total`, `min_total`: the runner's own count of tests, added up, and the lowest count a whole run
  may show. The owner sets it a little under the real number.
- `broken`: output that means part of the run never happened (a build error, an aborted host).

All are required. The last three exist because one test project can print its known failures while
another fails to compile: without them that would pass. They are judged whatever the exit code, as a
pipe, `;` or `|| true` hides the exit code of what broke.

| The command | Verdict |
|---|---|
| exits 0, no failed name, `broken` does not match, the total is at least `min_total`, the summary count is 0 or there is no summary line | pass, 0 |
| any exit code, at least one failed name, every name recorded, `broken` does not match, the total is at least `min_total`, the summary count equals the number of `failed` lines | pass, 0 |
| any failed name not recorded, whatever the exit code | fail, 1, the new names listed |
| any exit code, and `broken` matches, the total is under `min_total`, or the summary count differs from the number of `failed` lines | fail, 2, with the output's tail |
| any exit code, and no `total` line or a total of 0: no test ran, with `--partial` too | fail, 2 |
| exits ≠ 0 or has a failed name, and there is no summary line | fail, 2 |
| exits ≠ 0 with no failed name at all: nothing recorded explains it | fail, 2 |
| the output cannot be read whole: still arriving 10 s after the command ended, or a line over 64 MB | fail, 2 |
| killed by a signal | fail, 2 |
| the key or the file is missing, or a regex is invalid | fail, 2, saying which |

**A recorded test that no longer fails** does not change the verdict. For a pass, or a new failure in
a whole, unbroken run, the script prints
`RECORDED BUT NOT FAILING: <n>` and the names; Coder copies that into `notes` and the lead into the
recap. With `--partial` (a filtered run) neither this nor `min_total` is judged. No agent edits the file: the owner adds
and removes names.

**Flaky tests are not recorded.** When Coder's run fails only on new names, it may run the same
command once more. If that passes, it reports `test_result: pass` and names the test as flaky in
`notes`. The prover's baseline step already runs twice.

**Where the script and its files are found.** The script reads the `project.md` beside it and runs
the command in the current folder. Two trees may lack `.claude/`:
- *a source tree that is a linked worktree* (`--tree`): `team-contract.md` gains the rule that a
  `.claude/…` path in a `project.md` command means the session root's, called by absolute path;
- *the prover's worktree*: `open` gains `--root <session root>` and copies `project.md`, `project/`,
  `scripts/` and `hooks/lib/` from its `.claude/` when the worktree lacks them. A mutant still
  cannot touch `.claude/`.

**One runner per command.** `--cmd` wraps only the runner the regexes describe; anything else is
chained outside it, `node … --cmd 'A' && B`.

**Not covered:** two tests with the same printed name in different projects, a second suite inside
`--cmd` (skipped, or failing unseen behind the recorded failures), a run that loses fewer tests than
the margin under `min_total` with no `broken` line, skipped tests, a needed service that is down, a stale build. A project that wants
those checks keeps a script of its own around this one.

## Part 3. Generated files stay out of the review

`"generated_paths": ["docs/api.xml", "src/generated/**"]` in `project.md`: git glob paths from the
repo root. Rejected with an error: an absolute path, `..`, a leading `:` or `!`, and a pattern with
no literal folder or file name (`*`, `**`, `**/*.cs`).

`core/scripts/review-tree.sh` becomes the one home of "the change under review":

| Subcommand | Prints or does | Replaces |
|---|---|---|
| `pathspec` | the excludes, `.claude/` first | the hard-coded `':!.claude'` |
| `pathspec --generated` | the project's excludes only; nothing without the key | new |
| `diff <base> [--stat \| --cached]` | the diff | the readiness and prover commands |
| `untracked` | untracked files | the same |
| `hash <base>` | the `tree` value | the case-file one-liner |
| `snapshot <base> <dir>` | the round's snapshot | the gate's pasted block |
| `excluded <base>` | changed files the list left out | new |

- `tree-delta.sh` uses the same list.
- The key is read from the `project.md` beside the script, not from the tree under test, which may
  be a worktree without `.claude/`.
- **With no key set, `hash` and `snapshot` give byte-identical results to today's**, so a review in
  progress survives the update.
- fact-checker, hunters and the judge may run git only, not this script. Their brief carries the
  excludes and they add them to their `git diff`: fact-checker the full `pathspec`, as today;
  hunters, the judge and Reviewer only `pathspec --generated`. Those three see `.claude/` changes
  today, and must go on seeing them in a repo that tracks `.claude/`.
- An invalid list stops the step with the error; it is never read as "exclude nothing".

**A hand edit cannot hide.** `excluded` runs at the gate's start and in readiness. Each file it
prints is named in the case file, the readiness note and the recap, as "changed, not reviewed:
listed in `generated_paths`". It is a note, not a finding.

## Part 4. The prover and sibling repos

`"prover": {"setup": …, "test_one": …, "siblings": ["../lib-a", "../../group/lib-b"]}`: every repo
the build reaches by relative path, the siblings' own siblings included, as paths from the project
root. Without the key, `open` makes the plain worktree as before.

With it, `open` makes a container `.claude/worktrees/prover-<id>/`. Inside it, the worktree and each
sibling keep the positions they have to one another:

```
prover-1a2b3c4d/
  group1/project/      ← the worktree (what `open` returns)
  group1/lib-a/        ← a copy
  group2/lib-b/        ← a copy
```

- A sibling is copied as its working tree is now: tracked and untracked files, not ignored ones, so
  no build outputs. Its uncommitted edits are included, because the owner's own build uses them.
- Paths, and the layout, resolve from the session root (`--root`), not from `--tree`: a linked
  worktree has no siblings beside it. The worktree's content still comes from `--tree`. Refused, before anything is written: a path that is missing, not the
  top of a git repo, inside the tree or containing it, inside or containing another sibling, reached
  through a symbolic link, or whose common parent is `/`; and a tree whose own path holds a colon, which
  `GIT_CEILING_DIRECTORIES` cannot hold.
- `run` and `try` set `GIT_CEILING_DIRECTORIES` to `<tree>/.claude` and the tree, ahead of the caller's
  value, with or without siblings: git run above the worktree or in a copy finds no repo, neither the
  owner's nor one that `.claude/` itself is. From `.claude/` itself git still finds that second one, as a
  ceiling never applies to the folder git starts in. The cost: git started
  in a subfolder of the real tree finds none either. Without siblings, a tree path with a colon leaves
  the variable as the caller had it.
- Nothing is written in a sibling's real folder.
- `run`, `try` and `close` accept a worktree only inside a container this script recorded. `close`
  and the stale sweep remove the git worktree first, then the container, under today's rules (never
  a locked one, never one without a record).
- `setup` and the tests get `PROVER_TREE`, the real tree's path, since `../../..` no longer reaches it.
- `open` reports `siblings: [{path, files, bytes}]`.
- **The copies are not git repos, and they sit under the owner's project.** A tool that searches
  upward (shared build props, SDK pins, package feeds, git-based versioning) finds the project
  root's files, not those of the sibling's real parents. The adopter has no such files. A project
  that does puts them in place in `setup`; the template says so. A container outside the tree would
  avoid it, but then the prover would write outside `.claude/worktrees/`, its main safety rule.
- A test that writes into a sibling's copy is not undone between mutants. The template says so.

**Known limit:** the prover reads any failing exit as `killed`, so a flaky test can hide a surviving
mutant. That is so today on every stack; test-prover keeps naming a flaky baseline in `notes`.

## Parts 5 to 8

- **5. `lock-gate.sh`.** The default list adds, beside today's entries: `dotnet`
  build/test/run/publish/restore/watch; `go` build/test/run/install; `cargo`
  build/test/run/bench/check/clippy; `mvn`, `mvnw`, `gradle`, `gradlew`; `pytest`, `tox`, `nox`,
  `pip install`, `poetry install`, `uv sync`. JavaScript test runs stay out, as today. A project's
  own wrapper script still needs `heavy_commands`; the template says so.
- **6. `install.sh --doctor`** prints every `FAIL` line of harness-check, then its last lines as
  today. Its exit code does not change.
- **7. Text.** `delegation.md`: the quote hook uses the vendored `vendor/js-yaml.min.cjs`.
  `planner.md`: the glob becomes `.claude/rules/**/*.md`. `ai-workflow.md` § Branch policy reads
  `shared_branches`, with the hook's default when the key is absent.
- **8. No .NET pack.** With one adopter, which conventions are general C# and which are that
  project's own would be a guess. The adopter's project files carry them for now. **Revisit when a
  second .NET project adopts the harness**: what both need is the pack. `harness-maintenance.md`
  § Packs gets this line, so the trigger is not only in someone's memory.

## What a project writes

| Need | In `project.md` or its own files |
|---|---|
| the test suite is the surface | a testing guide, and its index row with `Surface` and `Red run: test` |
| test folders the harness does not recognise | `test_paths` |
| known failures | `known_failures`, the names file, and the Tests command wrapped in `test-verdict.cjs` |
| a build that rewrites tracked files | `generated_paths` |
| a build that needs sibling repos | `prover.siblings` |

The adopter's session keeps its Redis, skipped-test and stale-build checks in its own script, and
can hand the baseline comparison to `test-verdict.cjs`. Its build flag keeps the XML untouched,
which is better than excluding it; `generated_paths` is for a stack with no such flag.

## Calls made after the check

The builder's calls, for the owner to correct: `broken`, `total` and `min_total` are required;
`.claude/…` commands run from the session root; hunters, the judge and Reviewer keep seeing
`.claude/`; Coder gets one repair of a faulty red test; `test_paths` is a new key; an edited red
test goes to the owner, with no automatic re-proof; sibling copies stay under `.claude/worktrees/`.

## Order and acceptance

Five steps, each usable alone: (a) parts 5 to 8, (b) part 3, (c) part 2, (d) part 4, (e) part 1.
Part 1 comes last because its lead checks use part 3's snapshot.

1. `harness-check.sh` gains fixtures for each part and stays green, on a project with none of the keys too.
2. With no key set, `review-tree.sh` and today's snippets give the same bytes on the same tree, and
   the hunters', judge's and Reviewer's briefs add no exclude.
3. `test-verdict.cjs`: a fixture for each row of its table, plus a pattern that misses one name
   and a two-project run where one project does not compile.
4. `prover.cjs` with siblings: a `--tree` that is a linked worktree, nested siblings, a refused path of each kind, a crash between copy
   and record, and a check that the real siblings' files and `git status` are unchanged.
5. On a **scratch clone** of the adopter: `open` with its 5 siblings, the wrapped Tests command
   passing on the 5 known failures, one mutant killed and one surviving.
6. One `/fix-bug` run on a scratch clone with a planted bug: the test is written first, seen red,
   and green after the fix. Once more with a Coder reply that also touched code, to see it
   sent back, and once with a test that does not compile, to see the repair turn.

The adopter's own installation and project files are not touched. Nothing is pushed without the
owner's approval.
