---
description: Readiness — the last checks on the final tree before a merge request. Finds code changed since the branch's last adversarial review and runs mutants to see whether the tests notice the changed lines, and checks that what the diff's docs claim is true; with fixes on, a fresh Coder fixes what it found and it re-checks; writes a readiness file and a note for the merge request.
argument-hint: "[--base=<ref>] [--no-fix]"
---

A thin command: it resolves the base and dispatches the `readiness` agent in standalone mode.
The checks, the shapes and the readiness file are in
[`.claude/guides/readiness.md`](../guides/readiness.md); this file holds no procedure of its own.

## Input

Raw arguments: `$ARGUMENTS`. Parse out:

- `--base=<ref>` → the diff base. Default: resolve it as `/adversarial-review` does
  (`reviewer.md` § Procedure step 1: the merge-base against `origin/stable`, else
  `origin/master`, else `master`). Resolve it to a sha with `git rev-parse --verify`; a ref
  that does not resolve stops here, with the error.
- `--no-fix` → `fix: no`: report the findings and fix nothing. Without it, `fix: yes`: the agent
  dispatches a fresh Coder for its findings and re-checks (guide § Standalone fix).

## Dispatch

One `Agent` call, in the foreground (`run_in_background: false` when the tool takes it), with
`subagent_type: "readiness"` and this brief (guide § The brief):

```yaml
mode: standalone
base: <resolved sha>
source_tree: <git rev-parse --show-toplevel>
fix: yes                     # fix: no with --no-fix
```

Wait for its reply. Never edit a file, dispatch a checker or a Coder, or write the readiness file
yourself.

## Report

Print the agent's status block, which carries the readiness note: its lines unchanged and
complete, the two `---` lines included (a fence around it is acceptable; never a summary or prose
in its place). Then two lines: the base as you resolved it, `base: <sha> (merge-base with <ref>)`
or `base: <sha> (--base=<ref>)`, and the readiness-file path: the readiness-file path is always
the last line. Nothing else: no restated findings.
