---
ticket: FRONT-XXXX            # optional — delete this line if no ticket
title: <one line>
created: YYYY-MM-DD
status: draft
---

<!-- Canonical spec template. Planner copies this file and fills every
     section. Sections marked "delete if N/A" may be removed; all others
     are mandatory. Filename: YYYY-MM-DD-<topic-kebab>-spec.md -->

## Context
Why this change exists, who/what is affected, evidence (Jira link, log, repro).

## Goal
One sentence on the expected outcome.

## Non-goals
What is explicitly NOT in scope.

## Constraints
Stack pins (from `project.md` § Stack), relevant rules
from `.claude/rules/*`, and risk boundaries (payment, analytics, SEO paths).

## Repro Steps
<!-- Bug specs only — delete for features. Per .claude/rules/bug-fixes.md:
     reproduce BEFORE fixing. From a diagnosis (/fix-bug): the investigation's own steps. Steps
     it attempted but did not reproduce are labelled `assumed`; when the owner waived the repro,
     write `waived (D<n>)` and nothing else. -->
Numbered steps that reliably reproduce the defect locally, with the conditions they need: env
(prod/staging/local), the client and its state, build mode. The testing guide for the
scenario's surface names that surface's conditions.

## Implementation Plan
Ordered steps. Each step:
- intent (why)
- files touched
- per-step verification (build? scenario? test case?)

## Unit Test Notes
<!-- Consumed by Coder and Reviewer when the project has a test runner
     (project.md § Commands). -->
Which changed logic deserves test cases; expected behaviors per case.
Write exactly `n/a — no test runner` when the project has none.

## Test Scenarios
<!-- Consumed by Tester. Each scenario must be executable without reading
     anything else in this spec. Word it as the testing guide for its surface
     says (rules/packs/*/index.md, rules/project/guides-index.md). -->
For each scenario:
- name
- `surface: <name>` (`browser`, or the project's own surface name; absent means `browser`)
- preconditions (the starting state the scenario needs)
- URL (full, including port — Tester probes this host, nothing hardcoded)
- steps, as the surface's testing guide words them
- expected outcome, and the console, log or network lines that count
- evidence to capture
- bug specs only: `repro: yes` on each scenario that reproduces the bug, and in place of the
  single expected outcome, `expected (unfixed)` (the symptom) and `expected (fixed)`. Tester
  drives these before the fix and again after it, on the same steps.
- on a surface whose index row says `Red run: test`, each `repro: yes` scenario also names the tests to
  be written (file and test name), and its `expected (unfixed)` is the failure message they should
  show. The spec's other new tests may share their files, unless they need code the fix adds. When that
  surface stands for the user's, which has no testing guide, add
  `stands for: <that surface>`. Its URL is `n/a`; its steps are the testing guide's commands for running those tests.

## Open Questions
Anything unresolved that blocks the flow. Autonomous planning mode records
assumptions here as `ASSUMED: <what> — flag if wrong`.

## References
Jira, Confluence, Figma, file paths.
