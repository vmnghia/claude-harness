# Project facts

The one file a project writes to adopt the harness. Installed to `<repo>/.claude/project.md`.
Agents read its sections **by heading**, so keep the headings. Hooks read only the
`json harness` block. Anything left as `TODO` reads as "not available here": agents skip that
step and say so; they never guess a value.
After an edit: `node .claude/scripts/settings-check.cjs` names a setting the harness cannot use.

```json harness
{
  "shared_branches": ["main", "master", "develop", "release/*"],
  "test_runner_marker": "",
  "dev_ports": [3000],
  "measurement_lock": ".claude/runs/MEASUREMENT-IN-PROGRESS.md",
  "heavy_commands": null,
  "lint_on_request_only": false,
  "thoroughness": null,
  "prover": null,
  "readiness": null,
  "related_repos": null,
  "generated_paths": null,
  "test_paths": null,
  "known_failures": null,
  "packs": null
}
```

- `shared_branches`: `git-guard.sh` denies commits on, and pushes from or to, these. `*` is a
  glob. Default when absent: main, master, develop, staging, stable, production, release/*.
- `test_runner_marker`: a glob whose presence means "a test runner exists" (e.g.
  `vitest.config.*`). Empty: the session hook tries common markers.
- `dev_ports`: what Coder and Tester check with `ss -ltnp` before building or starting a server.
- `measurement_lock`: path of the multi-session measurement lock (`rules/multi-session.md`).
- `lint_on_request_only`: `true` = the `runner` agent lints only when asked; `false` (default) = report-only
  lint through the runner may run unprompted (`rules/autonomy.md`).
- `heavy_commands`: regexes (matched against the whole Bash command) that `hooks/lock-gate.sh` asks
  about while another session holds the lock. `null` = the default (builds, dev/start servers,
  installs, Lighthouse, harness-check; for .NET, Go, Rust, Java and Python also test runs). A list
  **replaces** the default, so repeat what you keep and add the project's own measurement scripts.
  A project's own wrapper script is not in the default: list it here.
- `thoroughness`: optional sizes for the teams, see `guides/thoroughness.md § Input`:
  `{"preset": …, "width": {…}, "dry_rounds": …, "max_agents": …}`; any key may be absent; `null` =
  the guide's `standard`.
- `prover`: how the test prover (`agents/test-prover.md`) prepares its throwaway worktree,
  `{"setup", "test_one"}`, plus `siblings` (below) for a build that needs other repos. `setup` runs once inside `.claude/worktrees/prover-<id>/`, three
  folders below the project root (e.g. `cp -al ../../../node_modules node_modules && rm -rf
  node_modules/.vite node_modules/.cache`); `test_one`
  runs one test file, `{file}` in it replaced by the file's path (e.g. `npx vitest run {file}`;
  absent = the Tests command). `null` = no recipe: the prover is skipped. The prover creates
  `.claude/worktrees/.gitignore` (holding `*`) when it is absent, so its worktrees stay out of `git status`.
  An existing one is left alone; if it does not ignore them, the prover's reply says `ignored: false`:
  add `*` to it.

  **The recipe must make tests load the worktree's source**, or every mutant seems to survive. For
  a single package the example's hard-linked copy is the cheap `setup`: its files are the main
  tree's, so remove the caches your runner keeps there. On another filesystem, or one without hard
  links, a real install (`CI=1`, below). Not a symlinked dependency folder: a tool that resolves
  its own dependencies by real path loads the main tree's, and a run writes its cache there. In a
  workspace (monorepo) sibling packages would load from the main tree, so `setup` installs the
  dependencies inside the worktree instead (e.g. `npm ci`, `pnpm install --frozen-lockfile`).
  A .NET recipe turns off MSBuild node reuse and the shared compiler server
  (`MSBUILDDISABLENODEREUSE=1`, `UseSharedCompilation=false`): the prover's sweep ends every
  process its run started, build servers included, which another session may then be using.
  On a compiled stack a plain test command works (one that builds as needed): the prover times
  one run after touching the first file it mutates, so the rebuild a mutant needs is inside its
  limit (three times that run, at least 60 s). A task runner with a content-hash cache answers
  that timed run from its cache, as the touch changed no content: force the run (the runner's
  no-cache flag) or call the plain test runner in `test_one`.
  A dependency install inside the worktree runs the packages' install scripts, and a git-hooks
  manager's script writes to the hooks folder of the main repo (a worktree shares its git dir), so
  it would rewrite your hooks: prefix `setup` with `CI=1` or the manager's own off switch (the
  prover reports any change there, and stops when `setup` made it). Ignored build outputs are not
  part of the worktree's clean state, so a `test_one` that reads a built package (a workspace
  package consumed from its build folder) must rebuild it first, or its mutants all survive.

  `siblings`: for a build that reaches other repos by relative path, every such repo, the
  siblings' own siblings included, as paths from the project root:
  `"siblings": ["../lib-a", "../../group/lib-b"]`. The prover copies each one as its working tree is
  now (uncommitted and untracked files, not ignored ones, so no build outputs) into
  `prover-<id>/`, at the same positions around the worktree, and writes nothing in the real ones.
  The worktree is then deeper than three folders: in `setup`, write `$PROVER_TREE` in place of `../../..`.
  It is the real tree's path, set for every command the prover runs, with or without `siblings`.
  Git run from `$PROVER_TREE` finds your repo; from a folder below it, no repo (`git -C "$PROVER_TREE/src"`
  fails): the worktree lies under your project, and git run above it must not act on your repo, nor on
  one that `.claude/` itself is (only git started in `.claude/` itself finds that one).
  Refused, with nothing written: a path that is missing, is not the top of a git repo, is inside or
  contains the project or another sibling, shares only `/` with the project, or goes through a symbolic
  link (the copy goes where the real folder is, and a build that follows the link would not find it);
  and any sibling at all when the project's own path holds a colon (git could not be kept off your repo).
  Absent, `null` or `[]` = no copies. Three limits. The copies sit under your project, so a tool that searches upward
  (shared build props, SDK pins, package feeds) finds the project root's files, not those beside the
  real sibling: put the ones the build needs in place in `setup`. The copies are not git repos, and
  git in a copy finds no repo, not the project's either: a build that reads a version from git there
  needs it given another way. And a test that writes into a sibling's copy is not undone between mutants.
- `readiness`: limits for the readiness checks,
  `{"max_iter": 2, "max_mutants": 20, "per_hunk": 3, "max_assertions": 5}` (fix rounds; mutants
  per run, and call-site mutants count toward it, and so do assertion tries; mutants per changed
  hunk, where the revert, the conditionals and the other kinds of one hunk count; assertion tries
  per run, each one more test run on a large suite, 0 turns the kind off); any key may be absent;
  `null` = those values.
- `related_repos`: other repos this one's docs and comments make claims about,
  `[{"name", "path", "branch"}]` (`path` absolute or from the project root). Before the fact
  checker (`agents/fact-checker.md`) runs, the readiness agent fetches each one with
  `git -C <path> -c core.hooksPath=/dev/null fetch origin <branch>`, which moves only its
  remote-tracking ref; the checker reads `origin/<branch>`, never your local checkout. A missing
  path or a failed fetch leaves those claims `unverified`. `null` = none: claims about this repo
  are still checked.
- `generated_paths`: tracked files a build rewrites, as a list of git glob paths from the repository
  root (`["docs/api.xml", "src/generated/**"]`). Reviews, the readiness checks and their snapshots
  leave them out (`scripts/review-tree.sh`). A change to one is never silent: the case file, the
  readiness note and the recap list it as "changed, not reviewed: listed in `generated_paths`", so
  look there for a hand edit. An absolute path, `..`, a leading `:` or `!`, and a pattern that names
  no folder or file (`**/*.cs`) are refused, and so is a block that does not parse: the review
  stops with the error. `null` = none.
- `test_paths`: files that are tests though the harness cannot tell by their name or folder (a helper
  or a project file in `Api.UnitTests/`), as the same kind of list (`["Api.UnitTests/**"]`), refused
  the same way. Readiness then counts a change there as `test`, not as unreviewed code. Markdown stays
  `doc`. `null` = only the names and folders `scripts/tree-delta.sh` knows.
- `known_failures`: for a suite that fails before any change. Put `scripts/test-verdict.cjs` into the
  Tests command, `node .claude/scripts/test-verdict.cjs --cmd '<the real test command>'`: it exits 0
  when the only failures are the recorded ones and the whole suite ran, 1 on a new failure, 2 when
  the run is broken or incomplete, or red with no failed test to explain it. Even a command that
  exits 0 gets a 2 when `broken` matches, no test ran, the total is under `min_total`, or the counts
  differ. Wrap only the one runner the regexes describe, and chain any other command outside:
  `node .claude/scripts/test-verdict.cjs --cmd 'A' && B`. All six fields are required. An example for
  `dotnet test --logger "console;verbosity=normal"`; the logger is part of it, because plain `dotnet test`
  prints its counts in another form, which these regexes do not match, and every run would then exit 2:

  ```bash
  node .claude/scripts/test-verdict.cjs --cmd 'dotnet test --logger "console;verbosity=normal"'
  ```

  ```json
  "known_failures": {
    "file": ".claude/project/known-failures.txt",
    "failed": "^  Failed (.+) \\[[^\\]]*\\]$",
    "summary": "^ *Failed: *(\\d+)",
    "total": "^ *Total tests: *(\\d+)",
    "min_total": 1800,
    "broken": "error (CS|MSB)\\d+|Test Run Aborted"
  }
  ```

  `file` (from the project root; keep it under `.claude/project/`, which the prover copies): one test
  name per line as the runner prints it, a line starting with `#` is a comment; only the owner edits
  it. Do not record a flaky test. The regexes see one output line at a time, without colours:
  `failed`'s group 1 is a failed test's name, `summary`'s the runner's count of failures, `total`'s
  its count of tests (several lines are added up), and `broken` is output that means part of the run
  never happened: it must not match a line a good run prints, such as a warning. `min_total`: run the whole suite, take its total, and set it a little under, by
  less than your smallest test project holds, so that losing one project shows. Raise it as the suite
  grows. `--partial` is for a filtered run (the prover's `test_one`): no `min_total`, no list of
  recorded tests that did not fail. `--log <file>` keeps the whole output.
  `RECORDED BUT NOT FAILING` and the names are printed after a whole, unbroken run that passes or has a
  new failure, when a recorded test did not fail; the verdict stays the same, and the owner then removes
  the name from the file.
  Not covered: two tests with the same printed name in different projects (one recorded hides the
  other), a second suite inside `--cmd` (it can be skipped, or fail unseen behind the recorded
  failures), a run that loses fewer tests than the margin under `min_total` with no `broken` line,
  skipped tests, a needed service that is down, a stale build. A project that wants those checks
  keeps a script of its own around this one. `null` = every failure counts.
- `packs`: which stack packs `install.sh` installs. `browser` (driving and testing a UI in a real
  browser), `node-ts` (Node and TypeScript conventions), `react` (React components and hooks),
  `nextjs` (Next.js apps). `null` = every pack, `[]` = core only. `react` requires `node-ts`;
  `nextjs` requires `browser`, `node-ts` and `react`; an unknown name or a missing requirement is
  refused. Edit the list, then run `install.sh --update`.

## Owner

Who approves pushes, MR/PR writes and anything on the "ask first" list (`rules/autonomy.md`).
The rules say "the owner"; this is who that is.

- Owner: TODO

## Stack

Pin every version that changes what the docs say. `web-reader` reads this table to pick
versioned docs URLs, and Reviewer uses it to flag APIs the stack can't run.

| Thing | Version | Where its docs live |
|---|---|---|
| TODO (framework) | | |
| TODO (runtime) | | |
| TODO (language) | | |

Client-side support policy (which browsers / how new an API may be): TODO

## Code layout

Where `rules/code-conventions.md` and the agents look for things.

- Source roots: TODO (e.g. `src/`, `server/`); server-only code: TODO
- Import aliases: TODO (e.g. `@app/*` → `src/*`); relative imports out of a root are banned: yes/no
- Icon folder + its import path: TODO (e.g. `src/components/icons/`, `@app/components/icons`)
- Reference icon to copy: TODO
- Helper folders: TODO (e.g. `src/helpers/`, with an index that re-exports)
- Exemplar spec (the density Planner should match): TODO (a path under `.claude/specs/`, or none)

## Commands

| Purpose | Command | Notes | Writes files |
|---|---|---|---|
| Build (Coder's gate) | TODO | the full pipeline, not a partial step | no |
| Dev server (Tester) | TODO | | no |
| Tests | TODO or `none` | `none` = Coder reports `test_result: n/a` | no |
| Lint | TODO | report-only, never `--fix`, through the `runner` agent. Copy the recipe from your packs' lint guide (e.g. node-ts: ESLint's JSON report, then `eslint-summary.cjs`) | no |
| Codegen | none | | no |

`Writes files: yes` marks a command that rewrites files in the working tree (an auto-fixing lint, a
formatter). The `runner` agent refuses any step whose first two words match such a command. List
the project's auto-fix scripts here as their own rows (e.g. `Lint (auto-fix) | <script> | | yes`).

## Dev server

If this project has no dev server because the test suite is the surface: write a testing guide, give its row in
`rules/project/guides-index.md` a `Surface` and `Red run: test` (`guides/harness-maintenance.md` § Packs,
Surfaces), and write `none` below.

- URL Tester opens: TODO (e.g. `https://localhost:3000`)
- Readiness: TODO (how long a cold start takes; what to poll)
- Certificate: TODO (e.g. self-signed: type `thisisunsafe` on Chrome's interstitial)
- Restart quirks: TODO

## Branches and promotion

- Production branch (what's deployed to prod): TODO (e.g. `main`)
- Is `.claude/` tracked in git here? TODO (yes: harness changes go through review; no: each developer installs their own)
- Branch naming: TODO (e.g. `<type>/<TICKET>-short-summary`)
- Flow: TODO (e.g. feature → main via PR; release branches; who merges)
- Commit style: TODO (e.g. Conventional Commits, ticket key as scope)
- Deploy-time traps: TODO or none (e.g. "staging and prod builds share an image tag: before a prod
  redeploy, check no release branch points at the SHA")

## Tickets and docs

- Issue tracker and key: TODO (e.g. Jira `ABC`, GitHub Issues)
- Wiki / long-form docs: TODO
- Where investigation reports go: TODO

## External systems

Mark each `yes` (and how to reach it) or `no`. Agents skip a `no` system instead of failing on it.

| System | Available | Access / notes |
|---|---|---|
| Error tracking (e.g. Sentry) | TODO | |
| Session replay (e.g. LogRocket) | TODO | |
| Log search (e.g. Kibana) | TODO | |
| Browser automation (chrome-devtools MCP) | TODO | |
| Wiki writes (e.g. Confluence drafts) | TODO | |

## Review checklist additions

Repo-specific items Reviewer checks on top of `agents/reviewer.md`'s generic list, e.g.
framework hazards, styling rules, banned imports.

- TODO

## QA fixtures

Pages or data Tester and repro-driver should use: a rich happy-path fixture and a minimal
boundary one (`rules/verification.md`).

- TODO
