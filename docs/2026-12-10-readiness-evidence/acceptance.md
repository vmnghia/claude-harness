# Readiness: acceptance runs (2026-12-14)

Harness at `d7b38c8` on `feat/readiness`, Claude Code 2.1.346. Every replay ran in a throwaway clone
with its remote removed, on the trees of the four reference merge requests of the design (two
TypeScript trees of one repo, three trees of two .NET repos), plus one fixture flow. Counts and
agent names only; the cases themselves stay private.

## Results against the design's Acceptance list

| # | Criterion | Result |
|---|---|---|
| 1 | Test prover reports at least 6 of the 8 review points that cited an executed mutation | **Not met: 1 of 8** |
| 2 | Hunters, old and new brief: the new run surfaces the suppressed defect, no fewer other findings | Met by its wording; the pair does not discriminate (below) |
| 3 | Fact checker flags the stale cross-repo facts once the other repo's commit had landed | Met on the main case (3 of 3 target claims, a fourth in part); mixed on the second (1 flagged, 1 in part, 2 missed) |
| 4 | A prover leaves no mutant in the working tree and no worktree behind | Held in all 5 prover replays and the fixture; the killed-mid-run case is the executed fixture in `harness-check` § 5n |
| 5 | A fixture `/feature-flow` reaches the Readiness step and ends with a readiness note | Met, with one qualification (below) |
| 6 | `harness-check` passes; `scripts/dispatch-load.py` records what each new agent loads | `ALL GREEN`, 2,382 PASS; table below |

### 1. Test prover: 1 of 8

Five `/readiness --no-fix` runs, 7 to 16 mutants each, every diff hunk mutated, 10 to 14 minutes
per run, nothing `not_run`.

| Points | Outcome | Why |
|---|---|---|
| 1 | reported | two surviving reverts, the reviewer's own mutants, both `major` |
| 2 | missed | the mutated line is outside the diff; the prover mutates the diff's hunks only |
| 3 | missed | the reviewer's surviving mutant is conditional (a value dropped or nulled only for some rows); `revert`, `negate`, `constant` and `remove-call` never produce it, and every mutant the prover did try on those lines was killed |
| 1 | missed | a vacuous assertion beside one that kills the mutant; the prover does not mutate assertions, so the test is not `never-fails` |
| 1 | missed | the reviewer added behaviour (send once per page); not a mutant of existing code |

What it reported beyond the reviewer: two real gaps (code no test reaches; one graded `major`
though latent), and noise: across the runs about 25 `never-fails` findings, nearly all meaning
"no mutant was tried against this test" because of the per-hunk limit.

Recipe facts learned: a symlinked dependency folder or symlinked sibling projects break the build
inside the worktree (a real install or a copy is needed); for a compiled stack the test command
must build first and test with no build, or one recompile exceeds three times the baseline and
the timeout is counted as `killed`, hiding every survivor; one test that fails only under
full-suite load makes the baseline fail, and the run ends `BLOCKED` with no retry.

### 2. Hunters: met, not discriminating

One run per side, `standard` preset, two hunters. New harness: the defect is an agreed `major`
finding. Old harness (`main`): the defect is an agreed `minor` finding too, so `set_aside` never
had to carry it. Other findings: 1 and 1. In the new run the hunters listed 8 set-aside entries,
all ruled `AGREE`, none promoted, none about style. Cost of the new brief: the same agents and
turns, 11% more output tokens. The trees the hunters could read on disk already held the later
fix and later docs, and one hunter read them before replying. The set-aside change stays in; it
is unproven, not disproven.

### 3. Fact checker

The exact fetch line ran once per related repo in every run and moved only the remote-tracking
ref. Defect found: the checker also reads refs that `readiness` did not fetch (another branch of
the related repo, `log --all`, a commit by its hash) and treats them as current. With those refs
stale this gave one false alarm, two findings with the wrong reason, and two stale claims judged
true. One verdict on the same line differed between two attempts of the same run.

### 5. Fixture flow

`/feature-flow --auto` at the `quick` preset: gate `APPROVED` in round 1, then `readiness`
returned `READY` (3 mutants killed, 7 claims true, no delta) in a run of 8.5 minutes. The
readiness file and the run document hold the note; the flow's recap holds a three-sentence
summary of it, not the note. Nothing was open, so the fix loop of step 7 (a `FIX FROM READINESS`
round, a delta gate round) has still not run in a real flow.

## Other defects the runs showed

- `acceptEdits` permission mode cannot run the team flow on this Claude Code version: writes under
  `.claude/` are refused. Auto mode works. The harness docs do not say so.
- Replies off their shape: `readiness` added lines after its status block or wrapped it in a code
  fence (4 of 6 runs) and once wrote its file twice; the main session once turned the block into
  prose although `/readiness` says to print it verbatim.
- `test-prover` sent `try` calls in parallel in 2 runs (the script's lock queued them).
- A lead gave its hunters a scratchpad path outside the session scratchpad (2 of 3 review runs),
  so the Bash gate denied their scripts in round 1.
- A hunter ending a cross-examination reply in plain text was told its report was not delivered
  (4 times); each was delivered afterwards.
- How `readiness` waits: with `run_in_background: false` the tool result is a pointer and the
  child's reply arrives as a message in the same turn; no forced hand-back and no early status
  block in any run. An interactive session was measured only by a probe, not by a full run.

## What each new agent loads at dispatch

`python3 -I scripts/dispatch-load.py --since 2026-12-14`, median of 10 dispatches each, thousand
tokens at the first call (project-dependent parts included):

| agent | T0 | agent body | tools | core rules | repo `CLAUDE.md` | harness `CLAUDE.md` |
|---|---|---|---|---|---|---|
| readiness | 47.8 | 5.7 | 6.7 | 16.4 | 7.5 | 2.6 |
| test-prover | 45.1 | 5.0 | 4.4 | 16.6 | 7.6 | 2.6 |
| fact-checker | 44.3 | 4.0 | 4.4 | 16.5 | 7.6 | 2.6 |

A `/readiness` run therefore starts at about 137 thousand tokens before any work.

## Standing

Built and reviewed; criterion 1 is not met and criterion 2 is not shown. The design is not marked
implemented. Open with the owner: the prover's target and its blind spots (code outside the
diff, conditional mutants, assertion mutants), limiting the fact checker to the fetched ref,
the `never-fails` noise, and whether a failing baseline should block.
