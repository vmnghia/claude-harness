# Lint: ESLint

How a Node or TypeScript project lints report-only through the `runner`. The rules (report-only,
never `--fix`, never a command `project.md` § Commands marks `Writes files: yes`; numbers only as
copies of printed lines) are in [`delegation.md`](../../../rules/delegation.md) § Runner briefs
and [`runner.md`](../../../agents/runner.md) § Lint. Consumers: the `runner`, and the main session
when it writes a lint brief or the Lint row of `project.md` § Commands.

## The recipe

Two steps; copy them into the Lint row of `project.md` § Commands:

```
1. <lint> -f json -o <run_dir>/eslint.json              allowed_exit: [0, 1]   timeout_s: 600
2. node .claude/scripts/eslint-summary.cjs <run_dir>/eslint.json $(git diff --name-only <base>) $(git ls-files --others --exclude-standard)
```

- **Step 1:** the linter writes JSON to the run folder. Exit 1 means "found errors", which is a
  result, not a failure. The JSON is one huge line, so never Read it.
- **Step 2:** `eslint-summary.cjs` is an optional helper for ESLint projects. It installs at
  `.claude/scripts/eslint-summary.cjs`, the path `project.md` lint recipes name. It prints the
  following, and the runner copies the lines verbatim into its status block's `lint`:
  - `TOTAL …`
  - the top `RULE` lines
  - `ERROR_FILE` lines
  - `CHANGED` / `CHANGED_ERROR` lines for the changed paths
  - `CHANGED_NOT_LINTED` for paths the linter never saw

  `CHANGED_ERROR` lines are the ones to act on. The rest is pre-existing debt. The untracked
  list matters: agents never commit, so a file the Coder created is untracked, and `git diff`
  alone would leave its errors in the "debt" lines.

## Package managers

The runner compares a step against the flagged commands of `project.md` § Commands after
normalising `yarn run X` → `yarn X` and `pnpm run X` → `pnpm X`; `npm run X` stays as it is,
because that is npm's own form ([`runner.md`](../../../agents/runner.md), pre-flight step 3). So
flag a yarn or pnpm command in its short form (`yarn format`: `yarn run format` is then refused
too), and an npm one with its `run` (`npm run format`).
