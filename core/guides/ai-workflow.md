# AI workflow — shared contract for Planner / Coder / Tester / Reviewer

Single source of truth for the cross-agent contract: how the orchestrator
routes between the agents and what agents are not allowed to do. What a peer
acts on (how it reports its result, the unit-test policy, the message shapes and
the question rules) is [team-contract.md](./team-contract.md), injected into
each peer at dispatch. Design history (2026-07-07 rearchitecture) predates the public harness repo.

## Roles and entry points

Four agents; Planner is **dual-entry**, the other three are subagents only.

The seven-agent **research team** (`/research`) has its own contract:
[research-workflow.md](./research-workflow.md). So does **`/adversarial-review`**
([adversarial-review.md](./adversarial-review.md)): the round's hunters
(`knobs.width.adversarial-reviewer`) and a judge, no spec, reusing Coder in findings-only mode.

- `/planner <requirement | FRONT-XXXX>` — executes `.claude/agents/planner.md`
  **inline in the main session** (interactive mode: AskUserQuestion allowed,
  session memory available).
- `Agent(planner)` — the same file dispatched as a subagent (autonomous
  mode: no user dialogue; assumptions recorded as `ASSUMED:` entries in the
  spec's Open Questions). The dispatcher MUST include a **context capsule**
  in the prompt — relevant session-memory facts (QA slugs, branch state,
  version-forcing tricks) — because subagents start cold.
- `/coder`, `/tester`, `/reviewer` — slim wrappers dispatching the matching
  subagent in `.claude/agents/<role>.md`.
- `/feature-flow <requirement | FRONT-XXXX> [--auto] [--no-test] [--max-iter=N]`
  — the full sequence. Interactive runs plan inline; `--auto` dispatches the
  planner subagent with a context capsule.
- `/fix-bug <FRONT-XXXX> [--run-research] [--fix-ticket=FRONT-YYYY] [--spec=<path>]` — the same
  team for a bug: diagnosis, the owner's decisions, a bug spec, a spec review and a red run
  before the fix (§ Bug mode).

Never duplicate an agent's procedure in a command file — commands select the
execution locus; agent files hold the procedure.

### Context capsule template

Every planner-subagent dispatch includes these items (the capsule is the
subagent's only memory — its quality bounds the spec's quality):

- the requirement / Jira key, verbatim
- the roster and the run-document path, when known (§ Team protocol)
- current branch + dirty-file summary (from the session-context hook line)
- test-runner presence (the session hook's `tests=` value)
- QA access facts: store slug(s), version-forcing steps, the testing guide's preconditions
- one-line constraints from related tickets / the program the ticket
  belongs to
- known gotchas that affect Test Scenarios (restart wait, cookie resets,
  and the ones your packs' rules name)

Omit what is genuinely unknown — never invent capsule facts.

## Spec + plan pair

Planner emits two files with the same date+slug stem under `.claude/specs/`:

- `YYYY-MM-DD-<topic>-spec.md` — from `.claude/templates/spec-template.md`.
- `YYYY-MM-DD-<topic>-plan.md` — via `superpowers:writing-plans`.

Callers pass BOTH paths to every dispatch. "Newest `*-spec.md` by filename
date + its sibling `-plan.md`" is fallback discovery only.

## Status blocks and unit tests

How each peer reports its result (the status block, the per-agent enums and payloads, severity)
and the unit-test policy are in [team-contract.md](./team-contract.md) § Status block contract
and § Unit tests — conditional policy. The lead's own block is in § What ends the flow.

## Iteration policy

- Three independent counters: `test_iter`, `review_iter` and `gate_iter`. All start at
  **0**, increment on each fix dispatch to Coder (a resume, in the team flow), and **never reset**.
- Default cap: **3** for `test_iter` and `review_iter` (`/feature-flow --max-iter=N`), **2** for
  `gate_iter` (`--max-gate-iter=N`). After a gate fix Tester re-runs; Reviewer does not.
- At the cap the orchestrator stops with `BUG_LIMIT_REACHED` or
  `REVIEW_LIMIT_REACHED` and hands back to the human.

Routing:

- Tester `BUGS_FOUND` → resume Coder with `failures[]`, `test_iter++`,
  then resume Tester.
- Reviewer `CHANGES_REQUESTED` → resume Coder with `findings[]`,
  `review_iter++`, then resume Tester, then Reviewer.
- Planner `NEEDS_CLARIFICATION` (autonomous only) → stop, surface questions.
- Coder `BLOCKED` → stop, surface blockers.

## Branch policy

No agent creates branches, commits, or pushes ([autonomy.md](../rules/autonomy.md)).
Orchestrator branch gate: if the current branch matches `shared_branches`
(`project.md`; absent: `git-guard.sh`'s default list), warn and ask whether to
create a feature branch (named per [git.md](../rules/git.md)) or proceed. Shown
even with `--auto`.

**Source tree.** Product source is read, edited, built and served in one place, the run's
source tree. It is the session's working directory unless the owner names another: a git
worktree cut for the fix, given by `--tree=<path>` or as the owner's answer at the branch gate.
The lead records it as `source_tree` and runs the branch gate there
(`git -C <source_tree> rev-parse --abbrev-ref HEAD`). The spec, the plan, the run document, the
evidence folder and the investigations stay under the session's own `.claude/`, and briefs give
those as absolute paths (2026-11-12: a first `/fix-bug` run worked in a worktree on the lead's
judgment alone).

## Team protocol

`/feature-flow` is a **lead and a team of persistent peers**, not a pipeline (design:
`docs/2026-10-22-team-flow-design.md` in the harness repo). The lead is the main session. The
peers are Planner (as a standby subagent), Coder, Tester and Reviewer, dispatched **once** per
run and reached by `SendMessage` after that, so each keeps its context for the whole run. The
adversarial review ([adversarial-review.md](./adversarial-review.md)) is the gate before the
owner, run by the lead as its orchestrator.

**Measured 2026-10-22 (Claude Code 2.1.308):** a parent's `SendMessage` resumes an idle subagent
at once and the subagent's reply to `main` reaches the parent; a subagent's `SendMessage` to a
sibling is accepted but the sibling is never resumed; subagents have no `ListAgents`. So peers
cannot talk to each other directly. **The lead is the switchboard:** every peer message is
addressed to a peer in `to:` but sent to `main`, and the lead forwards it verbatim, judging
nothing. The lead judges only when it decides.

### Roster and run document

The run document `.claude/runs/YYYY-MM-DD-<slug>.md` is the team's shared record. The lead is
its **only writer**. Its first fenced block is the state block, rewritten at every step
boundary and after every decision:

```yaml
state:
  mode: feature | bug    # absent means `feature`; `bug` is § Bug mode
  step: diagnosis | decisions | planning | spec-review | red | coding | testing | reviewing | gate | readiness | done   # the first two and spec-review, red: bug mode only
  test_iter: 0
  review_iter: 0
  gate_iter: 0
  readiness: {agent: <id>, readiness_file: <path>, rounds: <n>, fixed: [<ids>], changed_files: [<paths>], tester_since_fix: yes | no}   # step 7
  bug_ticket: FRONT-XXXX          # bug mode only, as the three lines below
  fix_ticket: FRONT-YYYY
  investigations: [<folder>, …]   # newest first
  repro: pending | REPRODUCED | waived (D<n>)
  widened: no | yes               # the one delta research run after a failed red check
  red_refix: no | yes             # the one spec fix after a not_executable repro scenario
  red_snapshot: {dir: .claude/runs/<run slug>-red, base: <sha of HEAD in the source tree>}   # § The red test only, as the three lines below
  red_test_fix: no | yes          # the one repair of a red test that could not be run
  red_sent_back: no | yes         # the one send-back for product code changed with the red test
  red_files: [{path: <path>, sha256: <sum>}]   # what was seen red; absent until then
  spec: <path>                    # both modes; written with SPEC_READY, or at creation with --spec
  plan: <path>
  source_tree: <absolute path>    # both modes; absent means the session's working directory (§ Branch policy)
  knobs: {…}   # resolved once per guides/thoroughness.md § Input; never re-resolved
  roster: {lead: main, planner: <agent id or inline>, coder: <id>, tester: <id>, reviewer: <id>}
  decisions:
    - {id: D1, by: lead | council | owner | assumed, question_id: QC1, question: <one line>, decision: <one line>, applies_to: [coder, tester, reviewer]}
  open_questions: [{id: QC2, from: coder, to: tester, blocking: no}]
  assumptions: [D3]      # decisions with by: assumed, listed in the recap
```

Then, appended verbatim as they happen, never condensed (a peer's reply goes in whole, its prose
and its block: a lead resumed in a new session has this file and no transcript, 2026-11-12): every status block, every `QUESTION`, `ANSWER`,
`OBJECTION`, `POSITION` and `DECISION`, under `## <step>` headings. A peer that is resumed or
re-dispatched reads the decisions first. The roster lives in the state block only: peers address
`main` and name roles in `to:`, so no peer ever needs an id and the lead sends no roster message
(every unneeded message to a standby peer is a wake). The standby brief names the roles on the team.

Every brief names the source tree when `source_tree` is set, at dispatch and on every resume
that asks for work in it.

**Standby brief** (Tester, Reviewer and the standby Planner at dispatch): the spec path, the
plan path, the run-document path, the roles on the team, and: "read the run document's decisions
when the lead calls you; until then answer the questions the lead forwards to you, with an
`ANSWER` block, and nothing else." Coder's capsule is the spec and plan as today, plus the
run-document path and the team's roles.

### Peer messages

The block shapes (`QUESTION`, `ANSWER`, `OBJECTION`, `POSITION`, `DECISION`) and the rules for
asking, answering and forwarding a question are in [team-contract.md](./team-contract.md)
§ Message shapes and § Questions. The lead Reads it too: it writes the `DECISION` blocks, resumes
a blocked asker and delivers non-blocking answers by those rules.

### Blockers and decisions

A peer that cannot proceed without a decision the spec does not make **stops with a blocking
`QUESTION` to the lead** instead of guessing or finishing wrong. `BLOCKED` is kept for what nobody
in the run can answer: a missing external system, a denied command, a destructive need.

The lead has three moves, in this order:

1. **The spec settles it** → `DECISION` with `by: lead`, quoting the spec line that settles it in
   `decision:`. A decision that cannot quote one is not move 1.
2. **It does not** → convene a council (below) → `DECISION` with `by: council`.
3. **Still open, or product intent** → the owner, with the positions attached (`AskUserQuestion`
   in an interactive run) → `DECISION` with `by: owner`. Under `--auto` nobody can answer: a
   council that converged becomes `by: assumed` and the run continues, with the id listed under
   `assumptions` and in the recap; a council that did not converge ends the run at the step
   boundary with `NEEDS_OWNER`.

Every `DECISION` is appended to the state block and sent to every peer in `applies_to`, which
acknowledges it in its next block's `decisions_applied` and acts on it. A `DECISION` delivered to an
idle standby peer needs no reply; it applies when that peer is next resumed. Tester never files a
recorded decision as a bug; Reviewer never flags it as drift. An `OBJECTION` to a `lead` or
`council` decision reopens it for one council round; an `assumed` decision is treated as `council`. An `OBJECTION` to an `owner` decision
**cannot be settled by the lead** or a council: it goes back to the owner, or ends `NEEDS_OWNER`
under `--auto`.

### Councils

A council is the lead putting one question to every peer at once, in one message each, and
each answering with a `POSITION`: Planner speaks for intent, Tester for what breaks, Reviewer
for conventions and the stack, Coder for cost and feasibility. The lead never speaks as a voice;
it rules. In interactive runs, where planning ran inline, a Planner subagent is dispatched on
standby so intent has its own voice.

One round, then the lead rules, unless two positions contradict on a **fact** (not a
preference): then exactly one more round, on that fact only, and the lead rules or goes to the
owner. Before every round the lead prints a **cost line**: who is convened and why, since each
position wakes a context.

### Bounds

- One follow-up per question; one council round, a second only on a factual contradiction.
- The evidence gate from [adversarial-review.md](./adversarial-review.md) § Debate rules applies
  to follow-ups and second rounds: a message with no new evidence is that peer being done.
- Owner questions are batched at a step boundary and asked once, with positions attached, unless
  a peer is blocked on one now.
- The lead relays blocks, never prose; prose stays in the run document.
- A round of parallel briefs to one teammate type counts once toward `--max-iter`; the width is
  the number of agents in that round. (Team-flow widths are 1; see `guides/thoroughness.md`.)

### Resume

`/feature-flow --resume [<run-document>]` and `/fix-bug --resume [<run-document>]` are the same.
Without a path, the run document is the newest `.claude/runs/*.md` whose first fenced block is
keyed `state:`; a readiness file, keyed `readiness:`, is never a run, however new, nor a case
file (`*-adversarial-*.md`, keyed `state:` too, the newest file while a gate round runs). From
the session's root:

```bash
ls -t .claude/runs/*.md 2>/dev/null | grep -v -- '-adversarial-' | while IFS= read -r f; do [ "$(sed -n '/^```/{n;p;q;}' "$f")" = 'state:' ] && { printf '%s\n' "$f"; break; }; done
```

The state block's `mode` decides the path (absent means `feature`), whichever command was
typed. In bug mode, `step: diagnosis` follows § Bug mode B1 (re-scan when the recorded folder
is settled, else its `AWAITING_HUMAN` rule); `decisions` and `planning` restart from their
beginning with no team, and at `planning` with a `spec:` already recorded (a widening was under
way) Planner revises the recorded pair, never writes a second one; `spec-review` and `red` restart from B4 with a fresh team; and the
branch gate is re-run only from `coding` on, and at `red` in a red-test run (one § The red test
covers, or with `red_snapshot` set). There, at `red`, the spec review is not repeated; after B4 and
the branch gate, with `repro` settled (`REPRODUCED` or waived), go to B7; a `REPRODUCED` run that lacks
`red_files` first: run B6a's check, then complete `red_files` (§ The red test, step 5; `red_tests` is in the
run document). With `repro: pending` and `red_snapshot` set, run B6a's check (a stop or a `code` line is handled as B6a says); with a `test` line in the delta, go to
B6b; otherwise start B6a. Every roster id is dead with the old session.
Re-dispatch Planner (subagent), Coder, Tester and Reviewer fresh, each with the spec, the plan,
the full `decisions` list and the standby brief; write the new roster; restart the current
`step` from its beginning (a half-done coding step runs again on the tree as it is, with Coder
told what the previous Coder reported). `test_iter`, `review_iter` and `gate_iter` are kept.
`knobs`, `source_tree` and the `red_*` fields are kept, never re-resolved; the gate's case file copies it. A `QUESTION` or `OBJECTION` that was open is re-raised by the
re-dispatched peer if it still applies. The gate resumes per [adversarial-review.md](./adversarial-review.md) § Resume.
At `step: readiness`, a case file without `## Final` (a step 7 gate round under way) is finished
first, per [adversarial-review.md](./adversarial-review.md) § Resume; then a fresh `readiness` is
dispatched with the recorded `readiness_file`, `fixed` and `changed_files`, which it continues,
and `rounds` counts on toward the cap. A non-`R` id in `fixed` with `changed_files` absent
(not `[]`, which is a Coder reply that changed nothing) means Coder never replied: those
findings are sent to Coder again (step 7.1) before readiness is dispatched. The lead resumes
Tester first when `tester_since_fix` is `no`.

## Procedure

The command executes this section and holds no procedure of its own. Every hunt, turn, ruling
and team block transits the lead's context. At any step boundary, when the lead's
context is at risk, it writes the state block, says so, and stops with the `--resume` command
rather than discovering it mid-gate.

0. **Branch gate**, as § Branch policy. Always, even with `--auto`.
1. **Planning.** Without `--auto`: Planner's procedure inline. With `--auto`: `Agent(planner)`
   with the context capsule. `SPEC_READY` → `spec_path`, `plan_path`. `NEEDS_CLARIFICATION` →
   stop. Create the run document with `step: planning`.
2. **Team up.** In **one message**: dispatch Coder (spec, plan, run-document path, the team's
   roles), Tester and Reviewer (standby brief), and, when planning ran inline, a Planner subagent
   (standby brief with the spec). Record the ids in the state block. `step: coding`.
3. **Coding.** Wait for Coder. A reply ending in a blocking `QUESTION` → § Blockers and
   decisions, then resume Coder. A `SendMessage` from any peer carrying a `QUESTION` → forward to
   its `to:` by id; its `ANSWER` → back to the asker. `IMPLEMENTED` → `step: testing`. `BLOCKED`
   → final `BLOCKED`.
4. **Testing.** Resume Tester: "the tree is ready; decisions so far: D…". Forward its questions
   to Coder and the answers back. `PASS` → `step: reviewing`; any scenario it reports `not_run` is not verified, and goes into
   the recap under that name with Tester's reason. `BUGS_FOUND` → resume Coder with
   `failures[]` ("FIX FROM TESTER"), `test_iter++`, then resume Tester (it re-drives what failed
   plus a smoke of the rest). At the cap → `BUG_LIMIT_REACHED`. `--no-test` skips this step and
   Tester's council voice, with a warning.
5. **Reviewing.** Resume Reviewer, with `exclude: <review-tree.sh pathspec --generated, or none>`
   (called as [adversarial-review.md](./adversarial-review.md) § Before the first round step 2
   says; its exit 2 → final `BLOCKED` with its message). Forward its rationale questions to Coder
   and the answers back.
   `APPROVED` → `step: gate`. `CHANGES_REQUESTED` → resume Coder with `findings[]` ("FIX FROM
   REVIEWER"), `review_iter++`, then Tester (step 4's loop), then Reviewer. At the cap →
   `REVIEW_LIMIT_REACHED`.
6. **Gate.** Run [adversarial-review.md](./adversarial-review.md) § Procedure with this session as
   orchestrator and the spec and decisions available to Coder: fresh hunters, cross-examination,
   debate, judge, synthesis. A hunter's routed question (its hunt reply's `questions[]`) goes to
   Coder by id and the answer back to the orchestrator before cross-examination. Only a
   `DECISION` recorded before the hunt was dispatched withdraws a finding: the `DECISION` block
   is quoted beside the `ANSWER` in the cross-examination message, so the hunter can object to it
   informedly (an `OBJECTION` to the lead). An `is_decision: yes` answer with no decision id is
   evidence for the cross-examination, never a withdrawal, and **the lead records no decision
   between a hunt's dispatch and that round's synthesis** (measured 2026-10-22: a lead did, and
   withdrew three findings under decisions it had just minted).
   The case file's `review_iter` is `gate_iter`; its cap is `--max-gate-iter`; the Reviewer
   loop's `review_iter` never enters the case file. `AGREED` blocker/major → **resume** Coder in findings-only mode, `gate_iter++`,
   then resume Tester unless `--no-test` (a fix can break a scenario), then fresh hunters. Cap
   (`--max-gate-iter`, default 2) → `REVIEW_LIMIT_REACHED` with the summary naming the gate.
   `ESCALATED`/`STALEMATE` at blocker/major → the owner, or `NEEDS_OWNER` under `--auto`. The
   gate's breaker → `STALLED`.
7. **Readiness.** Only after a gate that exits `APPROVED`; any other exit goes to step 8.
   `step: readiness`. Dispatch `Agent(readiness)` and wait for its block, with `mode: flow`, the
   gate's `base`, the `branch`, `source_tree` when set, `run_document` and `may_dispatch`: what
   the agent ceiling leaves once this dispatch is counted (no room for it: step 8, the recap
   saying readiness was cut at the agent ceiling). Record its id and its `readiness_file` in the
   state block's `readiness:`. Its checks, shapes and readiness file are
   [readiness.md](./readiness.md)'s (`guides/readiness.md`). The run's count rises by one at this
   dispatch and, after each of its blocks, by that block's `dispatched` minus the previous
   block's; the gate round's dispatches count as the gate counts them. `READY` → step 8.
   `BLOCKED` → step 8, the recap quoting its `block_reason` (`agent ceiling`: no room for its
   checkers; `baseline tests fail`: the suite fails in a clean copy of the tree). `FINDINGS` →
   a fix round, `readiness.rounds++`, at most `readiness.max_iter` rounds (readiness.md
   § Re-check):
   1. Open findings other than `delta` → resume Coder with `FIX FROM READINESS`, the
      `readiness_file` and those findings (`agents/coder.md` § Input); record the ids sent as
      `readiness.fixed` and, when Coder replies, its `changed_files` as
      `readiness.changed_files`. A Coder `BLOCKED` ends the step: step 8, its blockers in the
      recap. A fix that changed a non-test code file, here or by a gate fix in 2, →
      `readiness.tester_since_fix: no`, then resume Tester as step 6 does after a gate fix, and
      `yes` once it passes; under `--no-test` it stays `yes` and Tester is not resumed.
      A Tester `BUGS_FOUND` there is handled as step 4's loop
      handles it (Coder resumed with `failures[]`, `test_iter++`), then the step goes on; at
      `test_iter`'s cap the step ends: step 8, the open findings listed.
   2. An open `delta` finding → one gate round, only when it fits the ceiling (else the finding
      stays open). Starting it does not increment `gate_iter`; a fix inside it does, as step 6
      does. It starts with one write: the case file's `## Final` heading becomes
      `## Superseded final (r<N>)` in the same write as the state block's `round`,
      `round_kind: fix` (a fresh hunt over the delta, as § The loop gives a round after a fix) and
      `tree` rewrite, so readiness counts the case file unfinished until the round's exit writes a
      new `## Final`. Then take the snapshot `r<N+1>` and the delta against `r<N>` as adversarial-review.md
      § The loop step 5 does. It is one hunt round over the delta (§ A round); its hunters hunt
      the new code and never run the readiness checks. It takes no dry-check round for dryness
      (`dry_streak` stays as the gate's exit left it), but the uncovered-delta probe of § The loop
      step 2 still applies: it cannot exit `APPROVED` while a delta file is uncovered. With no new
      `AGREED` blocker or major and nothing uncovered it exits at once and writes its `## Final`;
      with a fix, § The loop applies as in step 6. Either way, an exit other than `APPROVED` (an
      `ESCALATED` or `STALEMATE` blocker or major, the agent ceiling) ends the step: step 8 with
      the gate's status and the open findings. The run document's first write in this round adds
      the `R` ids it covers to `readiness.fixed` (before the hunt), and each gate fix's
      `changed_files` to `readiness.changed_files` when Coder replies.
   3. Resume `readiness` by id with `fixed: [<ids>]` (those of 1 and 2), the `changed_files` of
      1 and of every gate fix in 2 together, and the new `may_dispatch`; it re-checks.
   A round that changed nothing (no file changed and no gate round ran: every finding
   `not_applicable`, or the gate round did not fit) ends the step: step 8, each open finding
   listed with its reason. A fix that touched only tests and docs raises no `delta` finding, so
   no gate round follows it; code a fix changed comes back as one. At the cap the flow ends with
   its usual status, the open findings listed by id in the recap.
8. **Finish.** `step: done`. Recap: spec and plan paths, run-document, case-file and readiness-file
   paths, `changed_files[]`, the three counters, every decision with `by:` and who it applied to,
   the assumptions, the scenarios Tester could not run (not verified, each with its reason),
   the `RECORDED BUT NOT FAILING` names and each test Coder's `notes` call flaky,
   remaining minors and nits, the readiness note verbatim (for the merge request; never a summary)
   and its open findings, each file `review-tree.sh excluded <base>` prints now, as "changed, not
   reviewed: listed in `generated_paths`",
   and the owner's next step (commit). Then the final block.

## Bug mode

`/fix-bug` runs a bug from its ticket to a fix proven against its repro (design:
`docs/2026-11-11-fix-bug-design.md` in the harness repo). It is [bug-fixes.md](../rules/bug-fixes.md)
run by the team. Bug mode **replaces § Procedure steps 0 to 2** with steps B1 to B6 below and
then hands over to § Procedure step 3. `--spec=<path>` enters at B4. Everything in § Team
protocol applies; the run document carries `mode: bug` from its first write, and it is created
at the start of B1 (`step: diagnosis`), named from the fix ticket when one was given, else the
bug ticket.

**Knobs.** The thoroughness flags resolve once and serve both the research run and the gate,
with two exceptions. `--max-iter` and the preset's `max_iter` belong to the fix phase only: a
research run started here gets research's own default cap (3). `--max-agents` is
**one ceiling per phase**: the research run counts from zero against it and so does the gate,
so a run can dispatch up to twice the number typed; the readiness step counts on the gate's phase
(step 7: its dispatches add to the gate's count).

**`--no-test`** is the owner's waiver of the repro: there is no Tester, so no red and no green
run. When the run document is created, on every entry (`--spec` included), record a `DECISION`
`by: owner` ("`--no-test` typed: repro waived") and `repro: waived (D<n>)`, warn once, and say
so in the recap's first line. Reviewer reads that decision in the run document. The gate's
hunters never read decisions: a "fixed without a repro" finding is withdrawn the usual way, by
Coder's answer citing `D<n>`, which was recorded before any hunt
([adversarial-review.md](./adversarial-review.md)).

**B1. Diagnosis.** `step: diagnosis`. Read the frontmatter of every
`.claude/investigations/*/findings.md` and keep the folders with `ticket:` equal to the bug
ticket and `kind: incident`, following `superseded_by`. The **settled** ones (`status: settled`),
newest first, are the diagnosis; where two disagree the newest governs. What happens next
depends on the newest `kind: incident` folder for the bug ticket, and on nothing older: exactly
one of the cases below applies. Older folders that are `open`, `stopped` or `on-hold` are ignored
(a run the owner declined at the go gate stays `stopped` for ever). A settled run of another
kind on the same ticket is not the diagnosis: list it for the owner in B2.
- **The newest is settled and `--run-research` was not given → pick up.** Record every settled
  folder in `investigations:` and go to B2.
- **There is none settled and none open, or `--run-research` was given → run research.** Execute
  `commands/research.md § New run` for the bug ticket in this session, with the knobs above,
  framed as `kind: incident`. Its Framing asks the owner, always, even with `--auto`. When a
  settled investigation exists, frame a delta run and say so. Write the new folder into
  `investigations:` as soon as it exists. How the run this command just ran ends decides the
  rest: settled → B2; `PARTIAL` (it stays `open`) → ask the owner whether to plan from it as it
  stands, run a delta, or stop; `AWAITING_HUMAN` and `STOPPED` → the bullets below.
- **The newest is `open`** and this command did not just run it. Open covers every unfinished
  run (just framed, paused, mid-critique, ended `PARTIAL`, or live in another session); do not
  guess which. Ask the owner: resume it, plan from it as it stands, run a delta, or stop. Under
  `--auto`: final `NEEDS_OWNER`.
- **Research returns `AWAITING_HUMAN`:** final `NEEDS_OWNER` with the action. On `--resume` in
  the same session, execute `commands/research.md § Resume` and carry on. From a new session
  that section's step 4 applies unchanged: the lead cannot be resumed and no fresh lead is
  started for an existing run. Offer what it offers (abandon, or a new `-2` run seeded from the
  old one) plus "plan from it as it stands".
- **The newest is `stopped` or `on-hold`, or the run just returned `STOPPED`:** final `BLOCKED`,
  quoting `status_reason`.
- **Next says "No build needed":** final `NO_BUILD_NEEDED`, quoting the Answer.
- **The owner answers "stop" or "abandon"** to any question above: final `BLOCKED`, summary
  "stopped by the owner".

**B2. Decisions.** `step: decisions`. Read the investigations' `## Open`, `## Options`,
`## Decisions` and `## Repro`. List what only the owner can settle and has not: Open rows whose
resolver is the owner, an Options table with no Decisions row choosing, and a Repro that is not
`REPRODUCED` (the choices: waive the repro and proceed on the evidence, try Red anyway with the
steps the investigation attempted, or stop). A Repro left `not_run` because its surface has
`Red run: test` is not a question for the owner: it stays `repro: pending` for § The red test.
On "waive", write `repro: waived (D<n>)` with the decision; on "stop", final `NOT_REPRODUCED`. Ask once, with `AskUserQuestion`, the research's
recommendation first in each. Each answer is a `DECISION` block `by: owner` in the state block;
`findings.md` is not touched. Nothing to decide: no pause. Under `--auto` with something to
decide: final `NEEDS_OWNER` listing the questions; a council never assumes an owner's decision
about a bug fix. § Procedure's first paragraph holds from B1 on: B2 is a step boundary after
what may have been a long research run in this session, so when the lead's context is at risk,
write the state block and stop with the resume command.

**B3. Planning.** `step: planning`. As § Procedure step 1, except that the run document already
exists (never create a second one) and `SPEC_READY` also writes `spec:` and `plan:` into the
state block. One more capsule item:

```yaml
diagnosis:
  investigations: [<folder>, …]     # newest first
  next: <the Next paragraph(s), verbatim>
  decisions: [D1, D2, …]            # by: owner, from B2
  bug_ticket: FRONT-XXXX
  fix_ticket: FRONT-YYYY            # defaults to the bug ticket
```

Planner writes a bug spec from it (`agents/planner.md`): the root cause in the investigation's
words, Repro Steps from its `## Repro`, and at least one Test Scenario marked `repro: yes` with
`expected (unfixed)` and `expected (fixed)`, unless the repro was waived.

**B4. Team up.** As § Procedure step 2, with three differences. **Coder also gets the standby
brief** and starts nothing. A standby Planner is dispatched in every bug run, `--spec` included,
so the spec's intent has a voice and a spec fix has an author. And B4 sets no `step: coding`:
the step becomes `spec-review` when B5 and B6 go out, `red` when only Red is still open, and
`coding` only at B7. In bug mode Coder is never resumed while `repro: pending`, with one
exception: `RED TEST` (§ The red test, B6a).

With `--spec` the run starts here: the run document is created with `step: spec-review`, `spec:`
and `plan:` as given, and is named from the spec's filename stem when no ticket was typed.
Check first that the sibling plan exists and that the spec has a `repro: yes` scenario, unless
this run's state block already says `repro: waived` (`--no-test`); a `waived (D<n>)` written
into the spec by an earlier run does not count. Otherwise final `NEEDS_CLARIFICATION` naming
what is missing.

**B5. Spec review** and **B6. Red** go out in one message. The one switch: when `repro: pending` and a `repro: yes` scenario's surface has `Red run: test`, follow § The red test
from here to B7 instead.

**B5. Spec review.** `step: spec-review`. Resume Reviewer: "SPEC REVIEW: read the spec and the
plan against the code as it stands and against the investigations: <folders>" (none with
`--spec` and no ticket). `SPEC_APPROVED` → nothing to do.
`SPEC_CHANGES_REQUESTED` → every `blocker` and `major` is fixed in the spec and plan before
coding. Under `--auto` the standby Planner applies them; otherwise the lead does. The Planner
is resumed with "FIX FROM SPEC REVIEW" and the `findings[]`. A finding whose fix changes an owner decision goes to the owner, not to a council.
One pass: no re-review of the fixes, no counter (after a widening the changed parts get their
own single pass). Reviewer keeps what it read for step 5.

**B6. Red.** `step: red`. Skipped when `repro: waived`. Resume Tester: "RED CHECK: drive only
the `repro: yes` scenarios on the tree as it is, against `expected (unfixed)`; run slug
<slug>". Its block lists a result per scenario (`reproduced`, `not_reproduced`,
`not_executable`) and evidence under `.claude/runs/<run-slug>-evidence/`.
- `REPRODUCED` → `repro: REPRODUCED` and the evidence paths into the state block.
- Read `repro_results[]` before the status. A `not_executable` scenario is a spec defect, not
  a red result: add it to B5's findings, fix the spec, set `red_refix: yes` and run Red again.
  That happens once per run: with `red_refix: yes` already set, a `not_executable` counts as
  `not_reproduced`. A spec fix from B5 that changes a `repro: yes` scenario's steps also makes
  Red run again.
- `NOT_REPRODUCED` → the owner chooses: widen the net, proceed on the evidence, or stop.
  Proceeding is a `DECISION` `by: owner` and `repro: waived (D<n>)`. Stopping is final
  `NOT_REPRODUCED`. Under `--auto`: final `NOT_REPRODUCED`. Never proceed silently.
- **Widening the net** is a delta research run whose question is the repro (B1's second
  bullet). When it settles, go back to B2 for what is new, then B3 with Planner revising the
  existing pair (the lead does it: widening never happens under `--auto`), then B5 on the
  changed parts and B6 again, with the same team. One widening per run: set `widened: yes`
  when it starts. A `NOT_REPRODUCED` after the widening leaves the owner two choices, proceed or
  stop.

**Branch gate.** As § Branch policy, always. In bug mode the branch gate runs after Red, not at
the start: [bug-fixes.md](../rules/bug-fixes.md) says not to prepare a branch before the repro
is confirmed, and nothing before this point edits source. (§ The red test edits source earlier, and
has its own place for the gate.)

**B7. Fix.** § Procedure steps 3 to 8 (coding, testing, reviewing, gate, readiness, finish), with
these additions to messages and none to routing:
- Coder's first resume: "the spec is final; repro: <state>; decisions so far: D…". That state
  is the repro confirmation `agents/coder.md` asks for; Coder does not reproduce again.
- Tester's "the tree is ready" names the `repro: yes` scenarios and the red evidence paths. A
  `PASS` needs each of them to meet `expected (fixed)` on the same steps, red and green
  evidence listed side by side. With `repro: waived` Tester says the red half is missing.
- The recap (step 8's, the readiness note verbatim in it) adds the investigation folders, the
  bug and fix tickets, the root cause in one line, the repro state, and the red and green
  evidence paths.
- With `red_files` in the state block, or an unproven test in the tree: § The red test, "The test
  stays what was seen red" and "Going on without red".

### The red test

On a surface with `Red run: test` a bug is shown by a failing test, which usually has to be written
first: Coder writes it, Tester runs it red. This section covers a run while `repro: pending` whose
spec has at least one `repro: yes` scenario on such a surface. The value is in the surface's row of
the testing-guide index (`rules/packs/*/index.md`, `rules/project/guides-index.md`): no column or an
empty cell means `drive`. Any other value stops the run: final `BLOCKED` naming the row. The lead looks
before B5 goes out and again after every spec fix. No other run enters this section; one whose repro is already waived (`--no-test` included) does not either.

The order is B5, the branch gate, B6a, B6b, then B7. B5's text above holds unchanged; B6a and B6b
replace B6.

1. **B5, the spec review, goes out alone**, and its fixes are made before the next step: the test is
   written from the final spec. The step stays `spec-review` until B6a.
2. **Branch gate**, as § Branch policy, always: the next step edits source. It is not asked again
   before a later B6a or B7 of the same session.
3. **B6a. Write the test.** `step: red`.
   - **The snapshot**, `review-tree.sh` below, before Coder's first `RED TEST`. Exit 2: final
     `BLOCKED` with its message. Then write `red_snapshot`. Taken once per run: when the state block
     has one, keep it, so that the check still covers everything written since.

     ```bash
     BASE=$(git -C <source tree> rev-parse HEAD)   # once; afterwards red_snapshot's base
     D=<session root>/.claude/runs/<run slug>-red
     bash <session root>/.claude/scripts/review-tree.sh --tree <source tree> snapshot "$BASE" "$D"
     (cd <source tree> && bash <session root>/.claude/scripts/tree-delta.sh "$BASE" "$D")   # the check
     ```
   - **Resume Coder**: "RED TEST: write the tests the repro scenarios name, and any other new test the
     spec puts in the same files; no fix; the spec has been reviewed: read its `repro: yes` scenarios
     again". Step 5 freezes whole files, so each is complete before it is frozen. When the tree
     already holds the test (after a spec fix or a widening), add what changed in the spec: Coder
     revises the test already in the tree. Coder replies `IMPLEMENTED` with
     `red_tests: [{path, name, message}]` and `test_result: red`. Any other `test_result` goes on to the check and B6b all the same: Tester's
     run decides, not Coder's.
   - **The check**, `tree-delta.sh` above, after every `IMPLEMENTED` reply to a `RED TEST` message.
     It prints one kind and path per file changed since the snapshot:
     - Exit 2, or `# no snapshot` as the first line: final `BLOCKED` with the message. It is
       never read as "only tests changed".
     - A `code` line with `red_sent_back: no`: set it to `yes` and resume Coder, "RED TEST: take your
       own changes to product code out of <paths>; leave a helper, fixture or test-project file the test needs,
       and reply `BLOCKED`, `test file: <path>`, for it", then the check again.
     - A `code` line with `red_sent_back: yes`, or Coder's `BLOCKED` with a blocker that starts
       `test file:`: final `BLOCKED` naming the paths. It tells the owner, for a file that belongs to
       the tests, to add its folder to `test_paths` in `project.md` and `--resume`; for a file a build
       rewrites, to list it in `generated_paths` and `--resume`.
     - A `doc` line is allowed. No `test` line means that no test was written or changed: go on, Tester
       runs one that was there already and reports a missing one `not_executable`.
     - Only then B6b.
   - **Coder replies `BLOCKED` with a blocker that starts `seam:`**: the test cannot compile without
     a production seam that does not exist. The owner chooses: name another seam that exists (the lead
     writes it into the spec, `red_refix` is not touched, then B6a again), or waive the repro.
     Allowing the new seam is not a choice here: it is product code before the red run. Under
     `--auto`: final `NEEDS_OWNER`. Any other `BLOCKED`: final `BLOCKED`.
4. **B6b. Red check.** Resume Tester: "RED CHECK: run the tests the `repro: yes` scenarios name, as
   their surface's testing guide says, and drive the `repro: yes` scenarios on other surfaces, on the
   tree as it is, against `expected (unfixed)`; run slug <slug>", with Coder's `red_tests` when it
   has replied. `reproduced` needs the test to have run and failed with the scenario's
   `expected (unfixed)`. A compile error, a skipped test or a missing test is `not_executable`,
   never red. Another test in the same files may pass or fail: only the repro tests decide red. Read
   `repro_results[]` before the status:

   | Tester's result | Next |
   |---|---|
   | `REPRODUCED` | step 5 |
   | `BUGS_FOUND`: a failure of the run, never a `fault` (a guide check failed, a service is down) | final `BLOCKED` naming it; no `red_*` field changes, and `--resume` runs B6b again |
   | `not_executable`, `fault: test` (does not compile, skipped, missing, misnamed) | set `red_test_fix: yes`; resume Coder, "RED TEST: repair <test>: <Tester's reason>; no fix"; B6a's check; B6b again. With `red_test_fix: yes` already set it counts as `not_reproduced` |
   | `not_executable`, `fault: scenario` (or no `fault`) | set `red_refix: yes`; fix the spec, as B5's findings are fixed; then B6a and B6b again. With `red_refix: yes` already set it counts as `not_reproduced` |
   | `not_reproduced` | the owner chooses, as in B6: widen, proceed or stop (after a widening: proceed or stop). Under `--auto`: final `NOT_REPRODUCED` |

   With several rows in one reply, a `not_executable` that may still be fixed goes first, the
   scenario's before the test's; one B6a then does both, and both flags are set. A widening goes as
   B6 says: B2, B3, B5 on the changed parts, then B6a and B6b again.
5. **Seen red.** For every `test` path the last check listed (tests, helpers, fixtures), and for the
   file of every test the `repro: yes` scenarios name (Coder's `red_tests[].path`: one that
   was in the tree before the snapshot is in no delta, and B7 could weaken it unseen), copy the
   file to `.claude/runs/<run-slug>-evidence/red-files/<path>`, so that a later edit can be undone,
   and take its sha256 (`absent` for a deleted file). Then, in one write of the state block,
   `red_files`, `repro: REPRODUCED` and the evidence paths. Then B7.

A run that ends after B6a and before B7 names in its recap the test files it leaves in the tree.

**Going on without red** (the owner proceeds after `not_reproduced`, or waives the repro for a
missing seam) is a `DECISION` `by: owner` and `repro: waived (D<n>)`, and no `red_files` is written.
The same question asks whether to keep the unproven test. Kept, it is an ordinary test that Coder
may change, and the recap says it was never seen red. Not kept, Coder's first resume in B7 says to
take it out.

**The test stays what was seen red.** Coder's first resume in B7, and the brief of a Coder
re-dispatched later, list the `red_files` paths: Coder does not edit them, and writes the tests that
go in other files. If it must edit one, it asks first (a blocking `QUESTION`), and that question goes
to the owner, never to a council; `--auto` ends `NEEDS_OWNER`. The lead compares the sums before each Tester resume and before the final block. A
difference goes to the owner, who accepts the changed test or has the edit undone (Coder copies the
file back from `red-files/`), recorded as a `DECISION`. Under `--auto` a difference ends the run:
final `NEEDS_OWNER`. After an edit the owner allowed or accepted, write the new sum and the new copy at
once: a decision covers one edit. An edit accepted at the final block is first run by Tester, as
§ Procedure step 4. No agent re-proves it red: that would need the exact unfixed tree rebuilt.

## Mechanical enforcement (hooks)

The prose rules are backed by hooks; every hook, its event and what it denies are in
[harness-maintenance.md](./harness-maintenance.md) § Hooks. The two this flow leans on most:

- `.claude/hooks/git-guard.sh` (PreToolUse on Bash) — denies pushes from/to
  shared branches, plain `--force`, commits on shared branches, and
  `--no-verify`, for every agent and session. **A git-guard denial is
  policy, not an error — never retry or work around it.**
- `.claude/hooks/session-context.sh` (SessionStart) — emits current branch,
  newest spec+plan pair, test-runner presence, and dirty-file count so agents
  don't re-probe.

## Tool boundaries

Enforced by subagent frontmatter; inline planner uses main-session tools.

| Agent              | Read | Edit/Write  | Bash                        | chrome-devtools | Atlassian | AskUserQuestion | SendMessage |
| ------------------ | :--: | :---------: | :-------------------------: | :-------------: | :-------: | :-------------: | :---------: |
| Planner (inline)   | ✅   | specs only  | —                           | —               | ✅        | ✅              | —           |
| Planner (subagent) | ✅   | specs only  | —                           | —               | ✅        | —               | `main` only |
| Coder              | ✅   | ✅          | project build/test/codegen + under `RED TEST` the testing guide's test commands + read-only git + `ss -ltnp` (no dev server) + scratchpad probe scripts + in bug mode, only when the lead says so, `rm` of an untracked file Coder created and `cp` from `red-files/` back to the file's own path | — | —  | —               | `main` only |
| Tester             | ✅   | —           | project dev server + `ss -ltnp`; stops only the server it started; the commands its testing guide names | ✅              | —         | —               | `main` only |
| Reviewer           | ✅   | —           | read-only git only          | —               | —         | —               | `main` only |

`SendMessage` carries only the team blocks ([team-contract.md](./team-contract.md) § Message shapes), always to `main`; the lead
forwards. Hunters and the judge never have it.

## Verification rule (inherited)

Tester verifies per [verification.md](../rules/verification.md) and the verification rule
for the scenario's surface (its pack index lists it), driving each scenario as the testing guide
for its surface says: scenario URL from the spec (nothing hardcoded). Where the surface has a dev
server, respect its restart wait (`project.md` § Dev server). Type-check passing ≠ verified.

## Bug-fix rule (inherited)

`/fix-bug` runs [bug-fixes.md](../rules/bug-fixes.md) as § Bug mode: Tester proves the bug red
before the fix and green after, on the same steps. In a `/feature-flow` run on a bug spec, Coder
still follows it: reproduce locally first, implement, re-verify against the same repro. Tester
mimics the real user flow in both: no programmatic navigation shortcuts.

## Run log

`/feature-flow` keeps a per-run evidence trail at
`.claude/runs/YYYY-MM-DD-<slug>.md` (gitignored; the installer adds the ignore line): the state
block first (§ Team protocol), then every agent status block and every team block, appended as
it arrives. Debug iteration loops there instead of
reconstructing them from conversation history.

## What ends the flow

The orchestrator's final reply always carries a single status block:

```yaml
---
agent: lead
status: READY_FOR_HUMAN_APPLY | BUG_LIMIT_REACHED | REVIEW_LIMIT_REACHED | BLOCKED | NEEDS_CLARIFICATION | NEEDS_OWNER | STALLED | NO_BUILD_NEEDED | NOT_REPRODUCED
spec: <path>
test_iter: <n>
review_iter: <n>
gate_iter: <n>
run_document: <path>
investigations: [<folder>, …]   # bug mode only
repro: <state>                  # bug mode only
summary: <one-line summary>
---
```

`NO_BUILD_NEEDED` and `NOT_REPRODUCED` are bug mode's: the diagnosis says there is nothing to
build, or the red check failed and the owner (or `--auto`) stopped (§ Bug mode B1, B6).

`NEEDS_OWNER`: an `--auto` run reached a decision only the owner can make and the council did
not converge, or an objection to an owner decision. `STALLED`: the gate's circuit breaker.

`READY_FOR_HUMAN_APPLY` means Coder IMPLEMENTED (+ `test_result: pass` when
a test runner present), Tester PASS, Reviewer APPROVED, and the gate `APPROVED` (or `REVIEWED`
with nothing at blocker/major); assumptions and open readiness findings, if any, are listed in
the recap. The human runs `git add` /
`git commit` / `git push` — agents never do.
