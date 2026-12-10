# Dispatch load baseline

Measured 2026-12-08 with Claude Code 2.1.339, `python3 -I scripts/dispatch-load.py --since <date>`. T0 is exact; columns are k tokens apportioned by characters.

## --since 2026-12-03

```
since 2026-12-03. T0 = exact first-call input tokens (median run). Columns = k tokens, apportioned by chars at that request's ratio.
agent                  n    T0 |   body  tools skillsagtypes    mcpdeferred    env userMD memory repoMD harnMD   core  packs  projR boiler prompt   misc | guides  cls3 c/t
planner                2  62.8 |    4.3   12.5   11.1    0.0    0.0    0.0    1.1    1.3    1.2    0.0    5.3   16.0    1.4    6.3    0.1    0.7    1.4 |    0.0   0.0 2.70
coder                  2  57.9 |    4.6    6.7   11.1    0.0    0.0    0.0    1.1    1.3    1.2    0.0    5.3   16.0    1.4    6.3    0.1    1.3    1.4 |    0.0   0.0 2.70
tester                 3  49.9 |    4.8   15.7    0.0    0.0    0.0    0.0    1.1    1.0    1.1    0.0    3.7   15.9    0.0    5.3    0.1    0.5    0.8 |    3.1   0.0 2.70
reviewer               2  46.4 |    4.7    6.6    0.0    0.0    0.0    0.0    1.1    1.3    1.2    0.0    5.4   16.1    1.5    6.4    0.1    0.7    1.4 |    0.0   0.0 2.68
adversarial-reviewer  22  43.3 |    3.4    2.5    0.0    0.0    0.0    0.0    1.2    1.3    1.2    0.0    5.5   16.5    1.5    6.5    0.1    2.2    1.5 |   21.1   0.0 2.63
runner                 7  42.3 |    4.1    2.5    0.0    0.0    0.0    0.0    1.2    1.3    1.2    0.0    5.5   16.5    1.5    6.5    0.1    0.5    1.5 |    0.8   0.0 2.63
web-reader             4  38.6 |    3.0    1.3    0.0    0.0    0.0    0.0    1.0    1.3    1.7    7.6    3.9   16.5    0.0    0.7    0.1    0.6    0.8 |    0.0   0.0 2.60
```

## --since 2026-11-01

```
since 2026-11-01. T0 = exact first-call input tokens (median run). Columns = k tokens, apportioned by chars at that request's ratio.
agent                  n    T0 |   body  tools skillsagtypes    mcpdeferred    env userMD memory repoMD harnMD   core  packs  projR boiler prompt   misc | guides  cls3 c/t
incident-investigator  2  72.2 |    4.7   17.6    0.0    0.0    0.0    0.0    1.0    0.8    7.4    5.6    3.6   16.0    0.0   11.8    0.1    2.8    0.8 |    0.0   0.0 2.57
coder                 17  71.2 |    4.3    6.8   11.7    0.0    0.0    0.0    1.0    0.8    7.5    5.6    3.6   15.9    0.0   11.7    0.1    1.5    0.8 |    0.0   0.0 2.58
repro-driver           1  66.6 |    2.8   13.9    0.0    0.0    0.0    0.0    1.0    0.8    7.5    5.7    3.6   16.2    0.0   11.9    0.1    2.2    0.8 |   16.9   0.0 2.54
research-lead          6  59.7 |    9.7   16.3    0.0    0.0    0.0    0.0    0.9    0.9    1.1    7.5    3.8   15.9    0.0    0.7    0.1    2.1    0.8 |   18.1   0.0 2.66
planner                6  59.6 |    4.2   12.5   11.2    0.0    0.0    0.0    0.9    0.9    1.1    7.4    3.7   15.8    0.0    0.7    0.1    0.3    0.8 |    0.0   0.0 2.68
tester                10  55.8 |    4.8   15.6    0.0    0.0    0.0    0.0    1.1    1.3    1.2    0.0    5.4   16.2    1.5    6.4    0.1    0.8    1.4 |    0.0   0.0 2.68
reviewer               6  43.7 |    5.0    6.7    0.0    0.0    0.0    0.0    0.9    0.9    1.1    7.5    3.8   15.9    0.0    0.7    0.1    0.3    0.8 |    0.0   0.0 2.65
research-critic       39  42.1 |    5.2    3.0    0.0    0.0    0.0    0.0    1.0    0.9    1.1    7.6    3.9   16.3    0.0    0.7    0.1    1.5    0.9 |   10.4   0.0 2.60
adversarial-reviewer  95  40.9 |    3.4    2.5    0.0    0.0    0.0    0.0    0.9    0.8    0.2    7.3    3.9   16.4    0.0    0.7    0.1    3.4    1.3 |   23.1   0.0 2.58
runner                11  40.2 |    4.1    2.5    0.0    0.0    0.0    0.0    1.0    0.9    1.2    7.7    3.9   16.4    0.0    0.7    0.1    0.8    0.9 |    0.0   0.0 2.58
searcher               7  38.3 |    2.3    2.8    0.0    0.0    0.0    0.0    0.9    0.8    0.4    7.4    3.9   16.3    0.0    0.7    0.1    1.8    1.0 |    0.0   0.0 2.59
web-reader            23  37.7 |    2.9    1.3    0.0    0.0    0.0    0.0    0.9    0.9    1.1    7.6    3.9   16.2    0.0    0.7    0.1    1.1    0.9 |    0.0   0.0 2.60
```

## after Task 3

First-call input tokens, one dispatch each (trivial brief, fresh `claude -p`, test project with a
3,029-byte root CLAUDE.md and two `load: always` project rules; no instruction file loaded, injected headings and markers present).

| agent | first-call input |
|---|---|
| adversarial-reviewer | 11,134 |
| review-judge | 10,166 |
| research-critic | 13,448 |
| research-judge | 11,502 |

## after Task 4

First-call input tokens, one dispatch each (trivial brief, fresh `claude -p`, test project with a
3,110-byte root CLAUDE.md and two `load: always` project rules, each with its own marker). Per transcript: only the
index marker is present, the other project rule's marker and the root `CLAUDE.md` marker are absent, and the injected headings
(`research-discipline.md` and the guides index; the packs' indexes for `runner`) are there. `writer` and `runner` also show a `nested_memory`
attachment for `.claude/CLAUDE.md`, which Claude Code adds when a role touches a file under `.claude/`; no `instructions` attachment.

| agent | first-call input |
|---|---|
| web-reader | 8,046 |
| searcher | 9,185 |
| writer | 8,662 |
| runner | 9,967 |

`web-reader` with a deliberately broken map entry in the test project: the hook emitted `Role context missing: …`
and the report carried `role_context: missing`; the map was restored.

## acceptance replay

A past thorough `/adversarial-review`, replayed on the same tree. Dispatch size per hunter, and
distinct findings per round.

| harness | adversarial-reviewer at dispatch | distinct findings per round |
|---|---|---|
| narrowed (this branch) | ≈15.2k | 2, 1, 1 |
| full loading (pre-branch), control | ≈35.4k | 5 |
| full loading (pre-branch), original run | — | 4 and a nit, 3, 4 |

The control found a major the narrowed hunters missed in nine hunts. A thorough hunter ends at
146k–190k tokens. `adversarial-reviewer`, `review-judge`, `research-critic` and `research-judge`
load everything again (Task 8a).

## after

Measured 2026-12-10 with Claude Code 2.1.340. The medians mix every dispatch since the branch started: the
narrowed review and research runs of Tasks 3 and 8 and the replay among them. One fresh `adversarial-reviewer`
dispatch after Task 8a (trivial brief, fresh `claude -p`, throwaway install): first-call input 28,684 tokens; its
`instructions` attachment lists the user's and the harness `CLAUDE.md`, the eight core rules and the pack indexes,
and no file is injected.

```
since 2026-12-08. T0 = exact first-call input tokens (median run). Columns = k tokens, apportioned by chars at that request's ratio.
agent                  n    T0 |   body  tools skillsagtypes    mcpdeferred    env userMD memory repoMD harnMD   core  packs  projR boiler prompt   misc | guides  cls3 c/t
tester                 2  49.0 |    4.8   15.6    0.0    0.0    0.0    0.0    3.4    1.4    0.0    0.0    5.4   15.9    1.4    0.0    0.1    0.0    0.9 |    0.0   0.0 2.71
planner                1  32.0 |    4.3   12.3   11.0    0.0    0.0    0.0    0.8    1.4    1.2    0.0    0.0    0.0    0.0    0.0    0.1    0.4    0.6 |    0.0   0.0 2.74
adversarial-reviewer  32  28.7 |    3.3    2.6    0.0    0.0    0.0    0.0    0.6    1.4    0.0    0.0    2.4   16.0    1.4    0.0    0.1    0.0    0.9 |    0.0   0.0 2.71
coder                  1  27.6 |    4.5    6.6   10.9    0.0    0.0    0.0    0.8    1.4    1.2    0.0    0.0    0.0    0.0    0.0    0.1    1.4    0.6 |    0.0   0.0 2.75
reviewer               1  15.6 |    4.6    6.5    0.0    0.0    0.0    0.0    0.9    1.4    1.2    0.0    0.0    0.0    0.0    0.0    0.1    0.3    0.6 |    0.0   0.0 2.73
research-critic        1  13.4 |    5.0    2.9    0.0    0.0    0.0    0.0    4.3    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    1.1 |    0.0   0.0 2.77
runner                13  12.3 |    4.3    2.6    0.0    0.0    0.0    0.0    0.9    1.5    1.3    0.0    0.0    0.0    0.0    0.0    0.1    0.9    0.6 |    0.0   0.0 2.50
research-judge         1  11.5 |    3.2    2.9    0.0    0.0    0.0    0.0    4.2    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    1.1 |    0.0   0.0 2.80
searcher               2  10.5 |    2.7    2.7    0.0    0.0    0.0    0.0    4.5    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.7 |    0.0   0.0 2.70
review-judge           1  10.2 |    2.2    2.5    0.0    0.0    0.0    0.0    4.2    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    1.1 |    0.0   0.0 2.80
writer                 1   8.7 |    2.1    2.6    0.0    0.0    0.0    0.0    3.2    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.7 |   15.8   0.0 2.71
web-reader             3   8.0 |    2.9    1.3    0.0    0.0    0.0    0.0    3.2    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.0    0.7 |    0.0   0.0 2.73
```
