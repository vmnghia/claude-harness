# Test-suite surface: acceptance runs (2026-12-22)

Claude Code 2.1.355, fresh `claude -p --model claude-opus-5-6 --permission-mode auto` sessions with no MCP
server, in throwaway clones with their remotes removed. The clones were not under `/tmp/claude-*`:
`review-bash-gate.sh` refuses a repo there. The project is the first .NET adopter with its five sibling
repos; the bug was planted (a wrong unit in one refusal text) and passed the whole suite unnoticed.
Every result below was read from the run document, the evidence logs, `git` and the file sums, not from
the lead's summary.

| Run | Harness | Expected | Result | Cost |
|---|---|---|---|---|
| Full `/fix-bug --spec … --auto --effort=quick --max-gate-iter=1` | 38c0fbb | red test first, red seen, fix, green, gate, readiness | met | $12.04 |
| Coder also changed product code (resumed at `red`) | 38c0fbb | sent back once, then red | met at the second try (below) | $2.18, $2.40 |
| The red test does not compile (resumed at `red`) | 38c0fbb | one repair, then red | met: `red_test_fix: yes`, second red check `REPRODUCED` | $2.52 |
| Browser-only bug, up to B6 | 38c0fbb | B5 and B6 in one message | met: both in one assistant message; Coder never resumed | $2.15 |
| Two new tests of one spec in one file, up to the frozen file | 32522be | spec not split, both written before red, only the repro test decides | met: both in one class, `REPRODUCED` | $3.02 |

## The full run

- The spec review went out alone, then the branch gate, the snapshot, `RED TEST`, the check, the red check.
- Red: the test failed on the unfixed code with the scenario's message. The red file's sha256 was the same
  at the end. Green on the same test.
- Reviewer and a two-hunter gate approved with no finding.
- Readiness: the prover opened a container with the five siblings; baseline 56 s, 5 mutants on the one-line
  fix. The revert was killed by the red test; one conditional mutant survived (a case no test read) and became
  a finding. Coder added the test and the re-check killed it. No worktree was left.
- The suite, run once more by hand afterwards: no new failure, the 5 known ones.
- One test outside the diff failed now and then under load; the agents named it as flaky and did not hide it.

## What the runs found

1. **The installed self-check failed two prover checks** in a project that sets `prover.siblings`: they read
   the project's own keys. Fixed (03e81e7); a full self-check in such an install is `ALL GREEN`.
2. **A red test's whole file was frozen**, so another test of the same spec could not join its class.
   Reviewer caught it in the spec review and the Planner moved the test. Fixed (32522be): the file is
   completed before it is frozen, and the last run above shows it on the spec that had to be split before.
3. **The first "product code" run stopped early**, because the hand-written run document did not say who
   had changed the code: Coder declined to undo a change it could not call its own, and the run ended
   `BLOCKED`. That is the safe outcome; with Coder's earlier reply recorded, the run went as designed.

## Not observed

- `/fix-bug` from a ticket through research on such a project (`stands for:`, `repro: not_run`).
- An owner answering questions: every run was `--auto`.
- An edited red file in B7, a missing seam, a service that is down, `test_paths` with `--resume`.
- The browser run had no chrome-devtools MCP: Tester drove a headless Chrome of its own.
- An existing test in the red test's file that pins the buggy behaviour: by the text, Coder asks the owner
  before it changes, and `--auto` ends `NEEDS_OWNER`.
- A project with a generated tracked file (`generated_paths`): fixtures only.
