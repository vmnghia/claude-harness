# Readiness: the last checks before a merge request

Status: approved by the owner 2026-12-10; built on `feat/readiness` (2026-12-11). Implemented: acceptance runs 2026-12-14 and 2026-12-15 put criterion 1 at 6 of 8 (1 of 8 as first built), criterion 2 met by its wording but not discriminating; the limits are in [the evidence](./2026-12-10-readiness-evidence/acceptance.md). Paths start with `core/`,
`packs/`, `docs/` or `scripts/`; an installed project sees `core/` as `.claude/`.

## Intent

The owner wants a merge request to be approved without test-coverage or logic comments. Today a
branch passes `/adversarial-review` and the human review still returns ten or more points. Most
of them are things the hunters cannot do or never saw. A dedicated agent should run those checks
on the final tree and hand what it finds to other agents to fix.

## Evidence

Four merge requests the owner named, each compared with its review case file (2026-12-10):

- **38 review points, all from one human reviewer**, none from a bot. The reviewer works in four
  passes: mutation testing, behaviour and other callers, a fact-check of the docs against other
  repos, and downstream data consumers. None was marked blocking; 27 led to a commit.
- **By kind:** documentation or comments 13 (about half are facts or line numbers gone stale
  against another repo), test coverage 10 (8 cite a mutation or test run the reviewer executed),
  outside the diff 8, missing edge case 2, question 2, logic defect 1, style 1, merge order 1.
  None was a breach of a written project convention.
- **What the hunters did with them:** could not have seen 12, never touched 18, examined and
  judged fine 6, saw but did not report 1, partly raised 1.
- **Three causes.**
  1. *The review ran on an early tree.* Hunters saw the first code commit (1 of 8 in one request,
     1 of 4 in two others). Later docs and fix commits, including fixes for the review's own
     findings, were never reviewed.
  2. *Hunters cannot run tests or check another repo.* Two hunters read a new test and wrote that
     it "can fail as it should"; a mutation run showed it never fails. One hunter repeated a fact
     from a day-old local clone of another repo.
  3. *A hunter suppressed the one logic defect.* It noted the defect as "not a finding … only
     trigger is a crafted link", so no other hunter could challenge it. `guides/adversarial-review.md`
     tells hunters that "hypothetical edge cases with no trigger" are a primary false positive.
- **All four runs used the `standard` preset** (2 hunters, 1 round). They give no evidence about
  more rounds, so this design adds none.
- **A lead agent that dispatches its own subagents and is resumed afterwards already works:**
  7 of 8 `research-lead` runs in local transcripts continued after dispatching children.
- **From the role-context replay (2026-12-09):** an agent that judges work finds less when its
  context is narrowed. New agents here load everything.

## Decisions (owner, 2026-12-10)

1. The points that matter most are test coverage and logic.
2. The final-tree pass and the cross-repo fact checks are run by a dedicated agent, not by
   hunters. Its findings go to other agents to fix.
3. One agent owns these checks. The flows dispatch it as their last step, and it can be
   dispatched by hand later.
4. Inside a flow, its findings go through the lead to the Coder already in the run.

## Goals

- A changed line that no test would notice is found before the merge request, by running mutants.
- A doc or comment line in the diff that states something false about this repo or a related
  repo is found before the merge request.
- Code committed after the last adversarial review is noticed, not shipped unreviewed.
- A hunter can no longer drop a suspected defect without another hunter seeing it.
- The human reviewer can see what was checked and skip those passes.

## Non-goals

- Replacing the human review, or promising zero comments.
- More hunter rounds or a different stop rule (no evidence here; listed in the role-context
  follow-ups).
- Mutation testing beyond the lines the diff changed.
- Style, line length, merge order, rollout steps.
- Fixing anything in another repo. Downstream consumers are reported as notes.
- A reminder at push time. Later, if re-runs get forgotten.
- Narrowing the new agents with `omitClaudeMd`. Only after a replay shows no loss.

## Anti-goals

- A mutant in the owner's working tree, even after a crash.
- A check that passes by not running. Every check reports `ran` or `skipped` with its reason.
- A checker that edits product code. Only Coder fixes.
- A write in a related repo other than a fetch of its remote-tracking refs.

## Approaches

| | What | Trade-off |
|---|---|---|
| 1. A command, main session as lead | `/pre-mr` runs the checkers and the fix loop | One more thing to remember; grows the main context |
| 2. Fold into the flows | The checks are steps of `/feature-flow` and `/fix-bug` | Never sees commits made after the flow ends |
| 3. A dedicated lead agent | One agent runs checkers and fixers | Cannot resume the flow's Coder, so fixes go to a fresh one |
| **Hybrid of 2 and 3 (chosen)** | One readiness agent, dispatched by the flows last and by hand later | Two levels of dispatch; inside a flow the lead relays fixes |

## Design

### 1. `agents/readiness.md`: the readiness agent

- Tools: Read, Grep, Glob, Bash, Write (its own file only), Agent. No SendMessage: it answers its
  dispatcher by its reply, and its checkers answer it the same way. Loads everything.
- Brief: `mode: flow | standalone`, the diff base, the branch, `source_tree` when the run has one
  (`guides/ai-workflow.md` § Source tree; it passes it on to both checkers), the run-document
  path and the agents the run may still dispatch (flow mode), `fix: yes | no` (standalone).
- **The reviewed tree.** The flows never commit, so there is no commit to diff against. The gate
  already saves each round's patch under `.claude/runs/<case stem>/r<N>/`. The case file's state
  block gains `branch:`; the readiness agent takes the newest case file with this branch, and
  compares that round's saved patch with today's `git diff <base>`, file by file. A file whose
  patch differs changed since the review. No case file for the branch: every changed code file
  counts as unreviewed. (Amended in review, 2026-12-11: only a case file with the same base
  counts; one with a later base would hide the code between the two bases.) (Amended 2026-12-17: a
  case file written before `branch:` existed counts for the current branch when its base is the
  same commit, the branch named as assumed; it is finished when its last `## ` heading is a final
  one, and its newest round folder is the snapshot even when older than its last round.)
- It fetches each related repo once (§ 3), dispatches the test prover and the fact checker in one
  message, and does the **delta check** itself: the files changed since the reviewed tree, split
  into code, tests and docs. Non-test code changed since the review is a finding of check `delta`. (Amended 2026-12-16: the
  delta finding ids were `D<n>` and collided with the lead's decisions `D<n>` in the run document;
  they are `R<n>`, for unreviewed.)
- It writes `.claude/runs/YYYY-MM-DD-readiness-<slug>.md`. Its first fenced block is keyed
  `readiness:`, not `state:`, so that `/feature-flow --resume` and `/adversarial-review --resume`
  never pick it up: tree, base, branch, mode, iteration, dispatched, each check with
  `ran | skipped` and a reason, the findings with id, check, severity, file, line, issue,
  evidence, state. Each checker's reply follows.
- Its status block carries `dispatched: <n>`; in a flow the lead adds it to the run's count
  (`guides/thoroughness.md` § Agent ceiling), and the agent stops dispatching at the number its
  brief allows.
- It ends with a status block: `READY`, `FINDINGS` or `BLOCKED`, and a **readiness note**: five to
  ten lines for the merge request description saying what ran (mutants run and killed, claims
  checked, each related repo and the date of the commit it was checked against) and what was
  skipped.
- **Re-check.** Resumed with the ids that were fixed, it re-runs only the checks whose inputs the
  fix touched. Cap: 2 fix rounds (`readiness.max_iter` in `project.md`, optional).

### 2. `agents/test-prover.md`: can a test notice this change?

- Tools: Read, Grep, Glob, Bash. Loads everything.
- **It works only in a throwaway worktree**, `.claude/worktrees/prover-<id>/`, made with
  `git worktree add --detach` (no branch is created) from the current commit of the tree under
  test, with that tree's uncommitted diff applied. It removes the worktree when it ends and
  before it reports, also on failure. Removing the worktree it made is its job, not a deletion
  to ask about; its file says so. `harness-check` already skips that folder.
- Steps:
  1. Set up the worktree by the project's recipe (dependencies, see § 6) and run the test command
     once. A failing baseline ends the check: `skipped: baseline tests fail`, with the output,
     and the readiness status is `BLOCKED` (amended in review, 2026-12-11: a suite that fails in a
     clean copy of the tree is not ready). Amended after acceptance, 2026-12-14: a failing
     baseline is run a second time first; only a second failure ends the check, and a pass the
     second time goes on, the tests that failed once named as flaky in the note.
  2. For each hunk of non-test code the diff changed, make mutants, at most 3 per hunk and 20 per
     run: **the revert** (put the base's lines back), then a negated condition, a constant or
     null in place of a value, a removed call. Amended after acceptance, 2026-12-14 (the four
     kinds caught 1 of the 8 review points): a `conditional` mutant, second after the revert,
     drops exactly one case the new code serves (never giving back the base's value there) where
     a flag, parameter or emptiness test decides it; and up to 5 `call-site` mutants per run flip the argument that
     selects the changed behaviour at a call site of a changed function, the only mutants
     outside the diff's hunks, counted against the 20 per run; a survivor of either is `minor`
     unless it is a revert in effect. Amended 2026-12-15: a selection step comes before any
     `conditional`: the prover lists the cases the flags, parameters and conditions in scope give
     the line, a case covered only with a non-empty value expected from the line by a test the
     diff added or changed (a test expecting null there does not cover it); it never drops the
     main case (that is the revert), drops an uncovered case first, at the line itself, not in a
     helper, and only orders the choice: it never skips a line that has a second case.
     One mutant at a time: apply, run the narrowest
     test command that covers the file (the whole suite when the recipe has none), record
     `killed | survived | not_run`, restore, confirm the worktree is clean.
  3. For each test the diff added or changed: if no mutant made it fail, report it as
     `never-fails` with the mutants that should have. Amended after acceptance, 2026-12-14:
     only with three facts the prover cites (the test is new or changed; a revert, or a mutant
     dropping the case it sets up, ran against it; an input in it that reaches a value the mutant
     changes), at most 5 per run; any other test is a count in a note.
     Amended 2026-12-15: assertion mutants, at most 5 per run after every code mutant and counted
     against the 20, the only mutants in a test file (one the diff added or changed): a test that
     killed a mutant runs again with the assertion that failed deleted, a `minor` finding when it
     passes and a remaining assertion claims the outcome the mutant changes; a test no mutant
     failed has its main assertion inverted, a `minor` finding when it still passes. Amended
     2026-12-15: `readiness.max_assertions` (default 5; 0 turns assertion mutants off) sets that
     limit.
- Findings: a surviving revert is `major` (the change itself is untested); any other survivor and
  a `never-fails` test are `minor`. Each carries the mutant's diff, the command, and the tests
  that ran.
- No Tests command in `project.md` § Commands, no `prover` recipe, or an active measurement lock:
  `skipped`, with that reason.

### 3. `agents/fact-checker.md`: is what the diff says true?

- Tools: Read, Grep, Glob, Bash (read-only git). Loads everything. It joins the agent types
  `hooks/review-bash-gate.sh` restricts, with read-only git allowed inside the related repos.
- Input: every doc and comment line the diff added or changed.
- **Claims about this repo** (a path, a line number, a symbol, "X is unchanged", "only Y reads
  this"): checked by reading the code at the current tree.
- **Claims about a related repo**: `project.md` gains `related_repos`, a list of
  `{name, path, branch}`. The **readiness agent** fetches each one before dispatching:
  `git -C <path> -c core.hooksPath=/dev/null fetch origin <branch>`, which moves that repo's
  remote-tracking ref and nothing else. The checker reads files with
  `git -C <path> show origin/<branch>:<file>` and never fetches, checks out, merges or pulls. A
  failed fetch makes every claim about that repo `unverified`, with the date of the copy read.
  Amended after acceptance, 2026-12-14 (the checker read other branches, `log --all` and commits
  by hash, all stale): a claim is judged only at `origin/<branch>` as fetched, a `branch` the
  entry configures (two entries may share a path); the gate denies every other ref there, a
  commit hash but to read it or to ask `merge-base --is-ancestor`, and what cannot be read so is
  `unverified`.
- **Downstream consumers**: for each identifier the diff renames, removes or changes the meaning
  of, it searches the related repos and reports each reader as a `note`, not a finding.
- Findings: a false or stale claim is `minor`, with the claim, the fact and where the fact was
  read. Each carries a provenance label as `rules/research-discipline.md` § 1 requires.

### 4. Hunters report what they set aside

- The hunt reply (`guides/adversarial-review.md` § Message shapes) gains `set_aside: []`:
  `{file, line, what, why}` for each suspected defect the hunter decided not to report.
- In cross-examination each other hunter rules on every set-aside entry: `AGREE` or `PROMOTE` with
  a severity. A promoted entry becomes a finding of that round. Its asserter is the hunter that
  promoted it, and the hunter that set it aside counts as having ruled `FALSE_POSITIVE` with its
  `why`. The existing rules then apply in the same round (turns, or the judge), with no extra
  round of rulings.
- § Finding discipline keeps its warning about hypothetical edge cases and adds: an input an
  outside party can craft (a URL, a header, a payload) is a trigger.
- This changes agents that judge work, so it ships only after the replay in Acceptance 2.

### 5. Where it runs

- **`/feature-flow` and `/fix-bug`:** a new step, Readiness, between Gate and Finish. The lead
  dispatches the readiness agent in `flow` mode.
  - `FINDINGS` → the lead resumes Coder with them ("FIX FROM READINESS", the findings-only shape
    the gate already uses), then resumes the readiness agent with the fixed ids.
  - A `delta` finding → the lead runs one gate round with those files as its `delta:`
    (`guides/thoroughness.md` § Delta and probed), bounded by `readiness.max_iter`; its fixes count
    against `gate_iter`. The hunters hunt
    new code; they do not run the readiness checks.
  - **A readiness fix does not by itself reopen the gate.** Fixes for prover and fact-checker
    findings are tests and docs. Only when a fix changes non-test code does the re-check raise a
    `delta` finding for those files, which costs one more gate round, bounded by `readiness.max_iter`.
  - At the cap the flow ends as it does today, with the open findings listed in the recap.
  - The step runs only after a gate that exits `APPROVED`: a tree that failed its gate is not
    ready, and a gate at its cap could not take a delta round's fix.
- **By hand:** `/readiness [--base=<ref>] [--no-fix]`, a thin command that dispatches the agent in
  `standalone` mode. With fixes on, the agent dispatches a fresh Coder itself in findings-only
  mode and re-checks. A `delta` finding is reported with the command that reviews the delta; the
  agent does not start hunters.

### 6. Stack recipes and injection

- The suite command is the Tests row of `project.md` § Commands, as today. How to set up a
  worktree and run one test file is project knowledge: `project.md` gains an optional `prover`
  key, `{setup, test_one}` (`test_one` takes a file). No pack ships a default: a pack cannot know
  the package manager or the runner. Without `setup` the check is skipped.
- **The recipe must make tests load the worktree's source.** A symlinked `node_modules` is right
  for a single-package project and wrong for a workspace, where sibling packages would load
  from the main tree and every mutant would seem to survive. The template says so beside the
  key. (Amended 2026-12-17: a symlinked one also broke a build plugin that resolves its own
  dependencies by real path, and a run wrote its cache into the main tree; the template's example
  is now a hard-linked copy with the runner's caches removed, a real install where hard links
  cannot be made.) First targets: one Node web app and two .NET workers (the repos of the named merge
  requests).
- **Enforcement.** The fact checker is gated by the existing hook. The prover is not: worktrees,
  test runners and build tools fit no allowlist. Its worktree rule is held by its file, by
  `harness-check`'s kill fixture and by Acceptance 4. A known gap, named here.
- `guides/readiness.md` holds the message shapes and the fix loop, at most 8,500 bytes, and
  `hooks/role-context.json` injects it for `readiness`, `test-prover` and `fact-checker`, so none
  of them depends on choosing to read it.

### 7. `harness-check`

- Tool boundaries for the three agents (none lists SendMessage) and their rows in the knob table;
  the fact checker in the Bash gate's matrix; the prover's worktree rule (a fixture that kills it
  mid-run and finds the main tree unchanged); the status and finding shapes against the guide;
  the map entries and the guide's ceiling; the two flows name the Readiness step; `--resume`
  ignores a readiness file; `branch:` in the case file; `set_aside` in the hunt and
  cross-examination shapes.

## Order of work

1. Hunters' `set_aside`, with its replay.
2. The test prover, its recipes and its fixture.
3. The readiness agent, its file and `/readiness --no-fix`.
4. The fix loop: the two flows, and the standalone Coder dispatch.
5. The fact checker and `related_repos`.
6. Acceptance replays.

## Left to the builder

- How mutants are chosen within a hunk, beyond the revert coming first.
- Exact message shapes and file names inside the guide.
- How the prover applies the uncommitted diff.

## Acceptance

1. **Test prover, on the past cases.** On the trees of the named merge requests whose tests run
   locally, the prover reports the surviving mutants the human reviewer reported: at least 6 of
   the 8 points that cited an executed mutation.
2. **Hunters, by replay.** The case where a hunter suppressed the logic defect, replayed with the
   `standard` preset under the old and the new brief: the new run surfaces the defect as a finding
   or a promoted set-aside entry, and reports no fewer other findings than the old run.
3. **Fact checker.** On the docs commits that went stale, it flags the stale cross-repo facts,
   given that the other repo's commit had landed.
4. A prover killed mid-run leaves no mutant in the main working tree and no worktree behind after
   the next run. (Amended in review, 2026-12-11: a prover agent stopped mid-run in a session that
   stays alive leaves its worktree until the 60-minute lease passes; "after the next run" holds
   after that. Amended 2026-12-16: the lease was 15 minutes, shorter than an agent's thinking
   between two calls, so a peer's `open` could judge a live run stale.)
5. A fixture `/feature-flow` run reaches the Readiness step and ends with a readiness note.
6. `harness-check` passes; `scripts/dispatch-load.py` records what each new agent loads.
