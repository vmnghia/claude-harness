# Readiness: acceptance runs (2026-12-14)

Harness at `d7b38c8` on `feat/readiness`, Claude Code 2.1.346. Every replay ran in a throwaway clone
with its remote removed, on the trees of the four reference merge requests of the design (two
TypeScript trees of one repo, three trees of two .NET repos), plus one fixture flow. Counts and
agent names only; the cases themselves stay private.

## Results against the design's Acceptance list

| # | Criterion | Result |
|---|---|---|
| 1 | Test prover reports at least 6 of the 8 review points that cited an executed mutation | 1 of 8 as built; 5 of 8 after the first changes; **met: 6 of 8** with assertion mutants and the selection step (§ Second day) |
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

## After the first round (same day)

The first round's defects were fixed on the branch (`5ed072f..5ffe7c2`, reviewed, two fix rounds)
and the affected replays repeated: all five prover trees and a sixth at `1aafcb1`, then three of
them again at `5ffe7c2`.

**What changed.** Two more mutant kinds: `conditional` (keep the new behaviour for one case, drop
it for exactly one other) and `call-site` (flip the selecting argument at up to five call sites of
a function the diff changed, the only mutants outside the diff's hunks). A try's time limit is
calibrated on a run that includes one rebuild, with a 60 s floor. A failing baseline is run twice
before the step blocks. A `never-fails` finding needs three cited facts, at most five per run,
everything else one count line. In a related repo the fact checker may name only the fetched
`origin/<branch>`. The reply shapes and the flow's recap were tightened.

**Criterion 1 now: 5 of 8.**

| Points | Outcome | Kind | Measured at |
|---|---|---|---|
| 1 | reported | `revert` (both `major`) | all rounds |
| 2 | reported | `call-site`, the reviewer's own mutants at unchanged call sites | `1aafcb1` |
| 1 | reported, both lines | `conditional` | `1aafcb1` |
| 1 | reported on 3 of its 4 lines | `conditional`, the reviewer's own mutants (1 of 4 at `1aafcb1`) | `5ffe7c2` |
| 1 | missed in all three rounds | the decisive lines are outside the diff and are not a call site of changed code |  |
| 1 | missed | assertion mutant (out of scope) |  |
| 1 | missed | added behaviour (out of scope) |  |

The three points reported at `1aafcb1` were not repeated on the final text. The target of 6 is
still not met; the two out-of-scope shapes and the out-of-diff point are the remainder.

**The other measurements.**

- `never-fails`: about 25 findings in the first round, 24 in the second on the compiled stack
  (the first rule did not work), 0 in the third, with one count line per run.
- Time limit: with a plain test command the calibrated limit judged every rebuild correctly; no
  try timed out in any later run. Runs took 9 to 17 minutes, 6 to 17 mutants.
- Fact checker: no unfetched ref read after the change; the first round's false alarm and
  wrong-reason findings are gone; a claim about a branch that is not configured comes back
  `unverified`. Its verdict on one line still differed between runs of the same tree, and three
  points of the second case stay missed.
- Survivors beyond the reviewer's points were mostly real gaps (code no test reaches, one of them
  the fix of the suppressed defect of criterion 2); a few were pre-existing gaps at call sites
  outside the change, and one conditional was equivalent in practice before the rule required a
  condition that can be false.
- Shapes: `readiness` returns the bare status block (it did not in 4 of the first 6 runs); the
  main session of `/readiness` still drops the block's separator lines in most runs, which the
  command now tolerates because the readiness file is the record.
- Not exercised by any run: the fix loop of step 7 in a real flow, a baseline that fails twice,
  a narrowing retry, a `never-fails` finding under the three-fact rule, an interactive session.

**Load at dispatch, final text** (median of 19 dispatches each over the day, thousand tokens; a
project with its own `CLAUDE.md` adds that on top, 7.5 in the table above):

| agent | T0 | agent body |
|---|---|---|
| readiness | 37.6 | 5.8 |
| test-prover | 36.0 | 6.2 |
| fact-checker | 34.2 | 4.5 |

## Second day (2026-12-15): assertion mutants and the selection step

The owner asked for assertion mutants. The branch gained a seventh kind and, after the runs
showed the `conditional` kind choosing a different case each time, a selection step
(`9e72ea2..ef80287`; one review, three fix rounds, each re-reviewed).

**What changed.** `assertion`, the only kind that edits a test file (in the prover's worktree
only), in two forms: re-run a killed code mutant with the one failing assertion removed, a
finding when a remaining assertion claims the outcome the mutant changes; and invert the main
assertion of a diff test no mutant failed, a finding when it still passes. At most
`readiness.max_assertions` tries per run (default 5, 0 turns the kind off). For `conditional`:
before writing one, the prover lists the cases in scope and which of them a diff test covers
(a test covers a case only by expecting a non-empty value from the line); it never drops the
main case, drops an uncovered case first, and still writes the mutant when every case looks
covered.

**Criterion 1: 6 of 8.**

| Point | Outcome | Kind | Last measured at |
|---|---|---|---|
| two reverts | reported, `major` | `revert` | `5ffe7c2` (three rounds) |
| a call site outside the diff | reported | `call-site` | `f7b00f5` (two rounds) |
| two unchanged call sites | reported | `call-site` | `9e47cdf` (two rounds) |
| a blind assertion beside one that notices | reported | `assertion`, form (a) | `f7b00f5` |
| two conditional lines | reported | `conditional` | `9e47cdf` (two rounds) |
| four conditional lines | reported on 3 and on 4 of the 4 lines in two runs | `conditional` | `ef80287` |
| lines outside the diff that no changed function calls | missed in every round |  |  |
| added behaviour | missed |  |  |

Only the last text change (`ef80287`) was followed by runs of the tree it targets; the other
points stand on the text they were last measured at, and that change does not touch their kinds
except to suppress fewer conditionals.

**The four-line point across the texts**, because it shows how much the wording decides: 0 of 4
lines as first built, 1 of 4 with the first conditional rule, 3 of 4 after its rewrite, 0 of 4 in
the next run of the same text (the conditionals dropped the main case), 0 of 4 in two runs while
a selection step could skip a line (it took a test that expects null for coverage and then wrote
no conditional at all), 3 of 4 and 4 of 4 once the step only orders the choice. One of those last mutants came from a narrowing retry.

**Assertion tries in the runs:** 40 over eight runs on both stacks, 1 finding (the reference
point, a real weakness of the test), no bogus finding; surviving form (a) tries whose remaining
assertions check other things were correctly not reported; no patch failed to compile. On a
large suite the five tries added about nine minutes to a run of thirteen.

**Still seen in the last runs:** the main session of `/readiness` rewrote or trimmed the status
block in most runs (the readiness file and the agent's own reply were exact); one conditional
dropped a case no real input reaches, against the rule; one run took 58 minutes through two
slow steps outside the prover, which ran 9. The prover's case lists are not written anywhere a
reader can see: only each mutant's `what` shows the case.

**Load at dispatch** (median of 8 dispatches each on the second day, thousand tokens, without a
project `CLAUDE.md`): readiness 37.7 (body 5.8), test-prover 36.7 (body 7.0), fact-checker 34.3
(body 4.5).

## Standing

Criterion 1 is met at 6 of 8, with two named blind spots (lines outside the diff that no changed
function calls; added behaviour). Criterion 2 is met by its wording and does not show that the
set-aside list rescues a dropped defect. Criteria 3 to 6 are met as stated above. Not exercised by
any run: the fix loop of step 7 in a real flow, a baseline that fails twice, a `never-fails`
finding under the three-fact rule, a full run from an interactive session. The design is marked
implemented with those limits.
