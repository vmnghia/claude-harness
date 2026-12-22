# Team contract — what a peer acts on

The part of the team flow's contract that Planner, Coder, Tester and Reviewer act on: the status
block, the unit-test policy, the message shapes and the question rules. The lead's part (roster
and run document, routing, iteration and branch policy, decisions, councils, the procedure, bug
mode) is [ai-workflow.md](./ai-workflow.md). `hooks/role-context.sh` injects this file into each
peer at dispatch; where no hook fires (the planner inline, the lead), the command Reads it. Each
peer's own file keeps its full payload block.

## Status block contract

Every agent ends its reply with a YAML-style status block:

```yaml
---
agent: planner | coder | tester | reviewer | orchestrator | lead
status: <enum-per-agent>
iteration: <n>                    # the caller's counter: test_iter, review_iter, gate_iter or the readiness round; 0 when none
spec: .claude/specs/YYYY-MM-DD-<topic>-spec.md
payload:
  <agent-specific fields>
---
```

### Per-agent enum and payload

| Agent    | Status                               | Payload (core fields) |
| -------- | ------------------------------------ | --------------------- |
| Planner  | `SPEC_READY` / `NEEDS_CLARIFICATION` | `spec_path`, `plan_path`, `summary`, `is_bug_spec`, `open_questions[]` |
| Coder    | `IMPLEMENTED` / `BLOCKED`            | `changed_files[]` (each: `path`, `note`), `notes`, `build_result`, `test_result: pass\|fail\|n/a\|red`, `red_tests[]` (each: `path`, `name`, `message`; it and `red` only in reply to `RED TEST`), `blockers[]`, `not_applicable[]` (findings-only mode: each `id`, `reason`) |
| Tester   | `PASS` / `BUGS_FOUND`; `REPRODUCED` / `NOT_REPRODUCED` (bug mode's red check) | `scenarios_run[]` (each: name, `pass \| fail \| not_run`, a reason with `not_run`), `failures[]` (each: scenario, expected, actual, evidence path of any type, relevant console or log lines); red check: `repro_results[]` (each: scenario, `reproduced \| not_reproduced \| not_executable`, `fault: test \| scenario` and a reason with `not_executable`, evidence path; on a test suite, a service that is down is a failure of the run, never a `fault`: `BUGS_FOUND`), `positive_control` |
| Reviewer | `APPROVED` / `CHANGES_REQUESTED`; `SPEC_APPROVED` / `SPEC_CHANGES_REQUESTED` (bug mode's spec review) | `findings[]` (each: severity, file, line, issue, suggestion), `summary` |

The two optional fields of a peer block, and the pause reply that carries none, are in § Message shapes.

`severity` values: `blocker | major | minor | nit`. Reviewer emits
`CHANGES_REQUESTED` iff ≥1 finding is `blocker` or `major`; otherwise
`APPROVED` (`minor`/`nit` may still appear informationally).

`NEEDS_CLARIFICATION`: in interactive mode Planner asks the user instead of
emitting it; the status survives only for autonomous-mode hard blockers
(Jira unreachable, self-contradictory requirement, unknown affected
surface).

## Unit tests — conditional policy

The flow keys on whether the project has a test runner: `project.md` § Commands
"Tests" (and the session hook's `tests=present|absent`, from `test_runner_marker`).
If it has one:

- **Coder** runs the project's test command before reporting; the Tests command's exit code is the
  verdict, and failures mean the work is not done (`test_result` in payload). Only under
  `RED TEST` (bug mode) is a failing test the work asked for.
- **Reviewer** maps the spec's `Unit Test Notes` to actual cases; uncovered
  changed logic is a finding (severity by impact).
- **Tester** exercises each scenario on its surface, as the testing guide says: the running app,
  or the test suite where that is the project's surface. Coder's own test run never replaces
  Tester's.

A `.claude/…` path in a `project.md` command is the session root's: call it by absolute path when
your source tree has none.

If absent: Coder reports `test_result: n/a`; Reviewer may note untested
logic informationally, never as a blocker.

## Message shapes

YAML blocks in `---` fences, last in the reply, one block per phase a message asked for. Ids:
questions are numbered by the asker with its role letter (`QC1`, `QT1`, `QR1`, `QP1`);
objections `O<n>`; decisions `D<n>` by the lead.

```yaml
---                                   # QUESTION (any peer → a peer or the lead, via main)
block: QUESTION
id: QC1
from: coder
to: tester | reviewer | planner | coder | lead
about: <file:line or spec section>
question: <one line>
options:                              # at most three; what the asker would do under each
  - <answer A → what I would do>
blocking: yes | no                    # yes: the asker has stopped; no: it continues on the first option
---
```

```yaml
---                                   # ANSWER (the asked peer → the asker, via main)
block: ANSWER
question_id: QC1
from: tester
answer: <one line>
evidence: <file:line, or D<n>>
is_decision: yes | no                 # "I chose this on purpose" vs "it just happened"
---
```

```yaml
---                                   # OBJECTION (any peer → the lead)
block: OBJECTION
id: O1
from: tester
decision_id: D2                       # or answer_id: QC1
why: <one line>
evidence: <file:line or scenario>
would_break: <one line>
---
```

```yaml
---                                   # POSITION (each peer → the lead, in a council round)
block: POSITION
question_id: QC1
from: planner | coder | tester | reviewer
position: <one line>
reasons: [<up to three>]
risk: <the biggest risk in this position>
---
```

```yaml
---                                   # DECISION (the lead → every peer in applies_to)
block: DECISION
id: D1
by: lead | council | owner | assumed
question_id: QC1
question: <one line>
decision: <one line>
applies_to: [coder, tester, reviewer]
supersedes: D0                        # optional
---
```

Every peer status block gains two optional fields: `decisions_applied: [D…]` (what it has
acted on) and `questions_asked: [Q…]`. A reply that ends in a `QUESTION` with `blocking: yes`
carries **no status block**: it is a pause, not a finished step, and no counter moves.

## Questions

A question is one `QUESTION` and at most one follow-up on the same id. The answer cites a
file:line or a decision id. After the follow-up the asker accepts, or raises an `OBJECTION` to
the lead. Nothing is argued in a third message. A pause reply may carry several `QUESTION` blocks in one reply
when the asker has several independent questions (Reviewer's would-be findings, Tester's
suspected decisions); the lead gets every answer and resumes the asker **once** with all of them.

- **Blocking** (`blocking: yes`): the asker stops and ends its reply with the block. The lead
  gets the answer (from the peer named in `to:`, or by deciding), sends every `DECISION` to its
  `applies_to` first, **then resumes the asker** by `SendMessage` with the `ANSWER` or `DECISION`.
- **Non-blocking** (`blocking: no`): the asker sends the block to `main` by `SendMessage` and
  continues on its first option. The lead forwards it, and delivers the `ANSWER` to the asker by
  `SendMessage`. Delivery to a busy peer is not yet measured; until it is, the rule is that the
  answer is delivered **when the asker next goes idle**, before any resume for another reason,
  and the asker then reconciles what it did with the answer. The asker's reply to a delivered
  `ANSWER` is a fresh status block; the step does not advance until it arrives. When a council is
  convened on a busy peer's non-blocking question, that peer is not woken: its stated
  first option is taken as its `POSITION`.
- **Forwarding is verbatim.** The lead copies the block, adds nothing, and sends it to the `to:`
  peer **by agent id** from the roster. Tester asks Coder "was this a choice?"; Reviewer asks
  Coder for a rationale; Coder asks Tester how it would drive something or Reviewer whether an
  import is allowed; anyone asks Planner what the spec meant.
- **Without the team's roles in its brief** (an agent dispatched by `/coder`, `/tester` or
  `/reviewer` alone) there is nobody to ask: the agent works as it did before the team protocol.

