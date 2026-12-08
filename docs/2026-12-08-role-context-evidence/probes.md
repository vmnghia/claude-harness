# Probes behind the role-context design

Run 2026-12-08 on Claude Code 2.1.339, each in a throwaway project **inside this repo** (a fresh
folder elsewhere is not a trusted workspace, and its project files are skipped), with
`claude -p --model haiku < /dev/null`, then deleted. Read the result from the subagent's
transcript under `~/.claude/projects/<project>/<session>/subagents/agent-*.jsonl`, not from what
the agent says.

## What each probe showed

| Probe | Setup | Result |
|---|---|---|
| `omitClaudeMd` | two agents, one with the key; a root `CLAUDE.md`, a `.claude/CLAUDE.md`, a `load: always` rule, each with its own marker word | the agent with the key had none of the markers and no memory index; the control had all |
| Path rules | the same two agents told to Read `x.ts`; a rule with `paths: ["**/*.ts"]` | the rule loaded in both |
| Preloaded skill | `skills: [probe-skill]`, `tools: Read`, `omitClaudeMd: true` | the skill body was in context; no skill listing |
| Hook injection | a `SubagentStart` hook in `settings.json` printing `hookSpecificOutput.additionalContext` | the text was in context; the hook's stdin carried `agent_type` |
| Cap | the hook emitting 9,500 / 12,000 / 20,000 / 40,000 characters by agent | 9,500 whole; the others a 2 KB preview and a file path |
| Chunk probe | three hook entries in one group, 9,000 characters each | all three whole, in no fixed order |

## Chunk probe

1. `P=<repo>/.tmp-roleprobe`; create `$P/.claude/agents`, `$P/.claude/hooks`.
2. `$P/.claude/hooks/role.sh`: read stdin, then print one JSON object whose `additionalContext`
   is a marker line, filler up to the size under test, and an end marker; take the marker's
   letter from `$1`.
3. `$P/.claude/settings.json`: one `SubagentStart` group whose `hooks` array has one entry per
   chunk, each `bash "$CLAUDE_PROJECT_DIR/.claude/hooks/role.sh" <letter>`.
4. `$P/.claude/agents/probe-role.md`: `tools: Read`, `model: haiku`, `omitClaudeMd: true`, body:
   list every token starting with `MARKER_`, no tools.
5. From `$P`: `claude -p --model haiku "Dispatch the probe-role agent … with the prompt 'go'." < /dev/null`.
6. In the newest subagent transcript for that project: every start and end marker is present,
   and the word `persisted` is absent.
7. `rm -rf "$P"`; `git status --short` shows nothing new.
