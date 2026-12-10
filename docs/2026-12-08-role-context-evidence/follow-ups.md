# Role context: follow-ups

Left open on purpose when `feat/role-context` was finished (2026-12-10). None changes behaviour a
session relies on today. Grouped by where the work is.

## Owner's wording calls (always-loaded rules, 10 bytes of `CLASS1_MAX` headroom)

- `rules/working-style.md` still calls `CLAUDE.md` "an index of rules, agents and hooks"; the hooks
  detail now lives in `guides/harness-maintenance.md`.
- `rules/delegation.md` cites a runner dispatch costing about 87k tokens; runner is narrow now.

## Found by the acceptance replay (review loop, not role context)

- The duplicate test ("60 % shared words") counted the same defect at the same file and line as
  new, which forced an extra round. A file-and-line test would catch it.
- A dry-check hunter's search matched session notes that named an earlier round's finding. Notes
  written during a review are visible to the fresh hunters that are meant to be independent.
- `/adversarial-review`'s per-round cost reference is garbled, so the orchestrator could give no
  estimate.
- In a non-interactive session the case file could not be written under `.claude/runs/`.
- A round is a sample: on one tree, full-loading rounds found 3 to 5 distinct issues each, and
  different rounds found different ones. One quiet dry-check round is weak evidence that nothing
  is left.

## Hook (`hooks/lib/role-context.cjs`, `hooks/role-context.sh`)

- `role_context: missing` (a role without Read) has no consumer: no dispatcher file says what to
  do with it. `web-reader` cannot tell an absent guides index from a lost injection.
- `project-always` reads `rules/project/*.md` only; Claude Code loads `rules/**`.
- An `@import` target is not confined to the project or the home directory, and the scan matches
  inside indented code blocks, HTML comments and a mixed ``` / `~~~` fence. Each yields at most a
  surplus `Read` line.
- `withoutRead` reads a one-line `tools:` only; a YAML list would be misread (no core agent uses one).
- Not tested live: whether `SubagentStart` fires when a standby peer is resumed, or what a
  long-lived peer still holds after compaction. The fallback sentence in each agent file covers both.
- Four node starts per dispatch of any subagent, mapped or not: cost not measured.
- A duplicated `hasOwnProperty` lookup.

## Installer (`install.sh`)

- `claude --version` in `--doctor` has no timeout.
- No fixture for a missing or unparseable map (silence and exit 0 were checked by reading).
- `--room` is called once per role per file; cache it if the map grows.

## Checks (`scripts/harness-check.sh`)

- The bug-mode enums and `positive_control`, `repro_results`, `is_bug_spec` in the moved table are
  not pinned to `guides/team-contract.md`.
- The guides-table row check does not require `/fix-bug`; the peers' "no Read" check is
  case-sensitive; the "exactly once" peer-name count is a partial guard.
- Nothing pins the maintenance guide's anchor links into `CLAUDE.md`; the widened § 5d check
  passes if the guide file is missing.
- The runner pin `outlives the step` would survive deleting the `never pkill` clause.
- The five-chunks installer fixture takes its expectation from `--plan` (anchored by two fixed names).
- A plugin-style agent name passes because it is unmapped; a mapped `x:y` would test the name guard.
- An installed-mode run in a repo with no code files fails two `paths: match no file` checks
  (older than this branch).

## Agents and docs

- `runner` reports a lingering process through `key_lines`, documented for failed steps only.
- The `verification.md` row in `CLAUDE.md` lost "measuring" and "restart waits" to the size ceiling.

## `scripts/dispatch-load.py`

- A wrong `--root` or `--agents` prints only a header and exits 0.
- No category for hook-injected text (it lands in prompt/misc); "median" takes the upper-middle run
  for an even count; two column headers touch; some dead code from the session script.
