# Readiness: the final-tree checks

The last checks before a merge request, on the tree as it is now. The `readiness` agent
owns them: it runs `delta` itself and dispatches `test-prover` (`prover`) and `fact-checker`
(`facts`). This guide holds the shapes and rules they share, injected at dispatch.

Consumers: `readiness`, `test-prover`, `fact-checker`, `/readiness`.

## The brief

`readiness` is dispatched with:

```yaml
mode: flow | standalone
base: <ref or sha>        # the diff base, resolved as /adversarial-review does
branch: <name>            # optional: absent, the source tree's current branch
source_tree: <absolute path>   # optional: absent, the working directory's repo root
fix: yes | no             # standalone only (§ Standalone fix)
run_document: <path>      # flow only
may_dispatch: <n>         # flow only: agents the run may still dispatch; absent, no limit
readiness_file: <path>    # flow resume: continue it; fixed:, changed_files: as a re-check
```

## The checks

| Check | Run by | Inputs | Skips with |
|---|---|---|---|
| `prover` | `test-prover` | the code hunks of `git diff <base>`, untracked files included, their call sites, and the tests it changed | `no Tests command`, `no prover recipe`, `measurement lock`, `baseline tests fail` |
| `facts` | `fact-checker` | the diff's doc and comment lines; `related_repos` at `origin/<branch>` | `no related repos` (and no such line) |
| `delta` | `readiness` | files changed since the branch's last adversarial review | never (no review: all unreviewed) |

Each check ends `ran | skipped`, with its reason when skipped; a check never passes by not
running. A checker that returns `BLOCKED`, or no status block, makes the readiness status
`BLOCKED`: its check neither ran nor skipped (`result: null`).

**The reviewed tree.** The last review of the branch is the newest case file
(`.claude/runs/*-adversarial-*.md`, by mtime) whose state block names this
`branch:` and the same `base:` and that holds `## Final`: its run ended. `REVIEWED` under
`--no-fix` counts, and the `delta` finding's `evidence` then says the review ended `REVIEWED`
with findings unfixed. An unfinished case file is not used: the agent falls back to the newest
finished one for the branch, else none, and the `evidence` says an unfinished review was
skipped (its path and round). Its snapshot is `.claude/runs/<case-file stem>/r<round>/`,
`round` from the same state block (`guides/adversarial-review.md` § The loop step 5).
`scripts/tree-delta.sh <base> <snapshot>`, run in the source tree, prints one `<kind>\t<path>`
line per file changed since that round (`code`, `test` or `doc`). No case file, or its snapshot
gone: it prints `# no snapshot` first and lists every changed file, all unreviewed.

## Findings

Every finding has one shape, `{id, check, severity, file, line, issue, evidence, state}`:

- ids `P<n>` (`prover`), `F<n>` (`facts`), `D<n>` (`delta`), per readiness file, never reused;
- `severity`: `major` for a surviving revert (or one in effect) and for a `delta` finding,
  `minor` otherwise;
- `state`: `open`, or `fixed` once a re-check no longer reproduces it.

**The `delta` finding.** One `D<n>` lists every `code` line of `tree-delta.sh`'s output:
`file` is the list of paths, `line: null`, `issue` says the code changed since the last review
(or that none was found), `evidence` names the case file and round compared (or
`# no snapshot`). `test` and `doc` lines are recorded in the file, never as a finding. No `code`
line: no `delta` finding.

## Readiness file

`readiness` writes `.claude/runs/YYYY-MM-DD-readiness-<slug>.md` (date from the session, slug
from the branch, kebab-case, at most five words, `-2` on collision). It and its snapshots
(`<stem>/c<iteration>/`) are all the agent writes. Its first fenced block is keyed `readiness:`,
never `state:`, so no `--resume` takes it for a run or case file.

```yaml
readiness:
  mode: flow | standalone
  branch: <name>
  base: <resolved sha>
  tree: <sha256, as guides/adversarial-review.md § Case file computes it>
  iteration: 0                 # re-checks done (§ Re-check)
  dispatched: <n>              # agents dispatched by this readiness run, all iterations
  reviewed: {case_file: <path or null>, round: <N or null>, snapshot: <path or null>, final: <its final status or null>}
  checks:
    - {check: prover, result: ran | skipped, reason: null, since: <c<n> or null>}
    - {check: facts, result: ran | skipped, reason: null}
    - {check: delta, result: ran, reason: null}
  changed_since_review: {code: [<paths>], test: [<paths>], doc: [<paths>]}
  findings:
    - {id: P1, check: prover, severity: major, file: src/x.ts, line: 42, issue: <one line>, evidence: <mutant diff, command, tests run>, state: open}
    - {id: D1, check: delta, severity: major, file: [src/y.ts], line: null, issue: <one line>, evidence: <case file, round or "# no snapshot">, state: open}
```

Then, in this order: `## Readiness note` (§ Readiness note), `## Delta` (the `tree-delta.sh`
output, verbatim), and one `## <check> reply` per checker reply, verbatim.
A re-check rewrites the block and the note and appends its replies under
`## Re-check <iteration>`.

## Status block

The reply is this block only: the readiness note lives in its `note: |`, never printed beside
it.

```yaml
---
agent: readiness
status: READY | FINDINGS | BLOCKED
readiness_file: .claude/runs/YYYY-MM-DD-readiness-<slug>.md
mode: flow | standalone
iteration: <n>
dispatched: <n>
checks: [{check: prover, result: ran | skipped, reason: null}, {check: facts, …}, {check: delta, …}]
findings: []                 # the open ones, in the shape above
note: |
  <the readiness note, verbatim>
block_reason: null
---
```

- `READY`: every check ran or skipped with a listed reason other than `baseline tests fail`,
  and no finding is `open`.
- `FINDINGS`: at least one finding is `open`.
- `BLOCKED`: a malformed brief, an empty diff against the base, a checker `BLOCKED` or silent,
  `baseline tests fail`, `tree-delta.sh` failing, the readiness file not written, or
  `may_dispatch` too small for the checkers needed (none is dispatched then). `block_reason`
  says which.

## Readiness note

Five to ten plain lines for the merge request, so its reviewer can skip
what was checked: per check what ran (mutants run, killed and survived; claims checked, each
related repo and the date read; the files changed since the review, or that no review was
found) and what was skipped and why; the open findings by id; the date. It claims nothing a
check did not do.

## Re-check

Resumed with `fixed: [<ids>]` and the fix's `changed_files` (by a flow's lead, or after its own
Coder: § Standalone fix), `readiness` re-runs only the checks whose inputs the fix touched:

- `delta` every time: code changed by the fix is code the review never saw;
- `prover` when `changed_files` holds a `code` or `test` file (`tree-delta.sh`'s kinds), with
  `recheck:` each fixed `P` finding's own mutant (its `evidence` diff; a `never-fails` one: its
  test), `since:` the snapshot of the last check whose prover ran (none: a first check), `focus`
  the `code` files changed and `focus_tests` the test files changed (both only with `since`);
- `facts` when it holds a `code` or `doc` file or a fixed `F` id's file: `focus` those,
  `recheck:` the fixed `F` ids.

A fixed `P` id is `fixed` only when that mutant is now `killed` (a `never-fails` or an
`assertion` one: its test fails under its evidence mutant) or `gone`, else `open`. Fresh
mutants go only on the hunks `tree-delta.sh --hunks` prints against `since`; `never-fails` is
judged only for a test the fix added or changed whose input drives a mutant of this pass (else
a note count). A `D` id is `fixed` when `delta` lists none of its code. A new finding gets the
next id. Each re-check is `iteration + 1`, at most `readiness.max_iter` (`project.md`; default
2): at the cap, report what is still `open`.

## Standalone fix

With `fix: yes`, after a check with open findings other than `delta`, `readiness` dispatches a
fresh `coder` with `FIX FROM READINESS`, the `readiness_file` and those findings
(`agents/coder.md` § Input), then re-checks with `fixed:` their ids; again while one is open, up
to `readiness.max_iter`. A `delta` finding is never sent to Coder: it stays `open`, its `issue`
and the note naming the command that reviews it, `/adversarial-review --base=<base>`.
`readiness` never starts hunters and replies once, after the last check.
