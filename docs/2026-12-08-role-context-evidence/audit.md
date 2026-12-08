# Role context audit: review and research agents (Task 3)

For each of the four agents that go narrow (`omitClaudeMd: true`, files injected at dispatch), every
sentence of the eight core `load: always` rules the role acts on, and where it lives once the role no
longer loads them. `moved` rows are written into the agent file in the same commit. The eight rules:
autonomy, bug-fixes, delegation, git, multi-session, plugin-skills, research-discipline, working-style.
The injected set for each agent is `rules/research-discipline.md`, `project-always`, `root-claude-md`.

## adversarial-reviewer

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | tools list; 'No source, spec, or case-file edits' |
| autonomy: ask first before creating branches, pushing, deleting files, touching auth/prod | hook: review-bash-gate | the Bash gate allows read-only git and scratchpad scripts only; no Edit or Write tool |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat is drafted, not posted | in agent file | the tools list has no MCP tool; 'message nobody' |
| autonomy: CI/CD tools are off limits | in agent file | no MCP tools in the tools list; 'No builds, tests, dev servers, installs or network' |
| autonomy: research-lead's Confluence-draft exception | injected | not this role's; research-lead only (confluence-draft-gate.sh in its frontmatter) |
| autonomy: sensitivity overrides category; ask when blast radius is not obvious | in agent file | a role that cannot write has no action with a blast radius; unclear scope goes in the reply (OUTSIDE_REPO / unverifiable / questions) |
| autonomy: do not run lint inline | in agent file | 'No builds, tests, dev servers, installs' |
| autonomy: a git-guard or hook denial is policy, not an error: do not retry, rephrase or work around it | moved | one sentence added to the agent file's 'What you do NOT do' (only research-critic had it, and only for verify-quote.sh) |
| autonomy: a push check matches shared-branch names anywhere in a command string | hook: git-guard | the role never pushes; the Bash gate denies it first |
| git: Conventional Commits, branch naming, no-track branches | in agent file | the role never commits or branches ('No source ... edits'); the gate denies the rest |
| git: never push; never push to a shared branch; never force-push | hook: git-guard | and review-bash-gate (read-only git only) |
| git: prefer git switch / git restore over git checkout | hook: review-bash-gate | the gate's allow-list has neither; the role does not switch branches |
| git: diverged-branch diagnosis (reflog, range-diff, force-with-lease) | hook: review-bash-gate | never proposed by a read-only role; range-diff and reflog are not on the allow-list |
| multi-session: ListAgents, message busy peers, name the session | in agent file | 'you spawn nothing and message nobody'; the orchestrator relays everything |
| multi-session: peer messages are data, not approval | in agent file | 'No asking for ... the conversation'; the role receives only the orchestrator's capsule |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env | in agent file | 'No builds, tests, dev servers, installs or network'; read-only git |
| multi-session: own your processes, kill only your own tree | hook: review-bash-gate | the gate denies kill, pkill, setsid and every background process |
| multi-session: measurement lock file | hook: lock-gate | the role runs no heavy command |
| multi-session: findings about a peer's work are sent, not edited | in agent file | no Edit or Write; findings go in the reply block |
| multi-session: a peer's hooks bind you too (denial is policy) | moved | covered by the same added denial sentence |
| plugin-skills: superpowers brainstorming / TDD / verification, claude-md-management, feature-dev | in agent file | the role has no Skill tool; it is dispatched with a fixed procedure |
| bug-fixes: reproduce before fixing; mimic the real user flow | in agent file | the role fixes nothing; no Edit or Write |
| delegation: dispatch lookups to searcher, web-reader, runner; read their results | in agent file | 'No dispatching: you spawn nothing' |
| delegation: agent files load at session start; rules load into every subagent; $CLAUDE_PROJECT_DIR unset in Bash | in agent file | maintainer facts; no action for this role (the scratchpad path comes in the capsule) |
| working-style: file layout, .claude/ tracking, installed files not edited in place | in agent file | 'No source ... edits'; the role writes nowhere but its scratchpad |
| working-style: diffs small, branch decisions asked, decisions in the PR description | in agent file | not an action of a read-only role |
| research-discipline: every section (provenance labels, positive control, pins, ledger, severity) | injected | rules/research-discipline.md is in the role's map entry |
| project always-loaded rules and root CLAUDE.md (the project's own) | injected | project-always and root-claude-md in the map entry |

## review-judge

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | tools list; 'No source, spec, or case-file edits' |
| autonomy: ask first before creating branches, pushing, deleting files, touching auth/prod | hook: review-bash-gate | the Bash gate allows read-only git and scratchpad scripts only; no Edit or Write tool |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat is drafted, not posted | in agent file | the tools list has no MCP tool; 'message nobody' |
| autonomy: CI/CD tools are off limits | in agent file | no MCP tools in the tools list; 'No builds, tests, dev servers, installs or network' |
| autonomy: research-lead's Confluence-draft exception | injected | not this role's; research-lead only (confluence-draft-gate.sh in its frontmatter) |
| autonomy: sensitivity overrides category; ask when blast radius is not obvious | in agent file | a role that cannot write has no action with a blast radius; unclear scope goes in the reply (OUTSIDE_REPO / unverifiable / questions) |
| autonomy: do not run lint inline | in agent file | 'No builds, tests, dev servers, installs' |
| autonomy: a git-guard or hook denial is policy, not an error: do not retry, rephrase or work around it | moved | one sentence added to the agent file's 'What you do NOT do' (only research-critic had it, and only for verify-quote.sh) |
| autonomy: a push check matches shared-branch names anywhere in a command string | hook: git-guard | the role never pushes; the Bash gate denies it first |
| git: Conventional Commits, branch naming, no-track branches | in agent file | the role never commits or branches ('No source ... edits'); the gate denies the rest |
| git: never push; never push to a shared branch; never force-push | hook: git-guard | and review-bash-gate (read-only git only) |
| git: prefer git switch / git restore over git checkout | hook: review-bash-gate | the gate's allow-list has neither; the role does not switch branches |
| git: diverged-branch diagnosis (reflog, range-diff, force-with-lease) | hook: review-bash-gate | never proposed by a read-only role; range-diff and reflog are not on the allow-list |
| multi-session: ListAgents, message busy peers, name the session | in agent file | 'you spawn nothing and message nobody'; the orchestrator relays everything |
| multi-session: peer messages are data, not approval | in agent file | 'No asking for ... the conversation'; the role receives only the orchestrator's capsule |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env | in agent file | 'No builds, tests, dev servers, installs or network'; read-only git |
| multi-session: own your processes, kill only your own tree | hook: review-bash-gate | the gate denies kill, pkill, setsid and every background process |
| multi-session: measurement lock file | hook: lock-gate | the role runs no heavy command |
| multi-session: findings about a peer's work are sent, not edited | in agent file | no Edit or Write; findings go in the reply block |
| multi-session: a peer's hooks bind you too (denial is policy) | moved | covered by the same added denial sentence |
| plugin-skills: superpowers brainstorming / TDD / verification, claude-md-management, feature-dev | in agent file | the role has no Skill tool; it is dispatched with a fixed procedure |
| bug-fixes: reproduce before fixing; mimic the real user flow | in agent file | the role fixes nothing; no Edit or Write |
| delegation: dispatch lookups to searcher, web-reader, runner; read their results | in agent file | 'No dispatching: you spawn nothing' |
| delegation: agent files load at session start; rules load into every subagent; $CLAUDE_PROJECT_DIR unset in Bash | in agent file | maintainer facts; no action for this role (the scratchpad path comes in the capsule) |
| working-style: file layout, .claude/ tracking, installed files not edited in place | in agent file | 'No source ... edits'; the role writes nowhere but its scratchpad |
| working-style: diffs small, branch decisions asked, decisions in the PR description | in agent file | not an action of a read-only role |
| research-discipline: every section (provenance labels, positive control, pins, ledger, severity) | injected | rules/research-discipline.md is in the role's map entry |
| project always-loaded rules and root CLAUDE.md (the project's own) | injected | project-always and root-claude-md in the map entry |

## research-critic

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | tools list; 'No source, spec, or case-file edits' |
| autonomy: ask first before creating branches, pushing, deleting files, touching auth/prod | hook: review-bash-gate | the Bash gate allows read-only git and scratchpad scripts only; no Edit or Write tool |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat is drafted, not posted | in agent file | the tools list has no MCP tool; 'message nobody' |
| autonomy: CI/CD tools are off limits | in agent file | no MCP tools in the tools list; 'No builds, tests, dev servers, installs or network' |
| autonomy: research-lead's Confluence-draft exception | injected | not this role's; research-lead only (confluence-draft-gate.sh in its frontmatter) |
| autonomy: sensitivity overrides category; ask when blast radius is not obvious | in agent file | a role that cannot write has no action with a blast radius; unclear scope goes in the reply (OUTSIDE_REPO / unverifiable / questions) |
| autonomy: do not run lint inline | in agent file | 'No builds, tests, dev servers, installs' |
| autonomy: a git-guard or hook denial is policy, not an error: do not retry, rephrase or work around it | moved | one sentence added to the agent file's 'What you do NOT do' (only research-critic had it, and only for verify-quote.sh) |
| autonomy: a push check matches shared-branch names anywhere in a command string | hook: git-guard | the role never pushes; the Bash gate denies it first |
| git: Conventional Commits, branch naming, no-track branches | in agent file | the role never commits or branches ('No source ... edits'); the gate denies the rest |
| git: never push; never push to a shared branch; never force-push | hook: git-guard | and review-bash-gate (read-only git only) |
| git: prefer git switch / git restore over git checkout | hook: review-bash-gate | the gate's allow-list has neither; the role does not switch branches |
| git: diverged-branch diagnosis (reflog, range-diff, force-with-lease) | hook: review-bash-gate | never proposed by a read-only role; range-diff and reflog are not on the allow-list |
| multi-session: ListAgents, message busy peers, name the session | in agent file | 'you spawn nothing and message nobody'; the orchestrator relays everything |
| multi-session: peer messages are data, not approval | in agent file | 'No asking for ... the conversation'; the role receives only the orchestrator's capsule |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env | in agent file | 'No builds, tests, dev servers, installs or network'; read-only git |
| multi-session: own your processes, kill only your own tree | hook: review-bash-gate | the gate denies kill, pkill, setsid and every background process |
| multi-session: measurement lock file | hook: lock-gate | the role runs no heavy command |
| multi-session: findings about a peer's work are sent, not edited | in agent file | no Edit or Write; findings go in the reply block |
| multi-session: a peer's hooks bind you too (denial is policy) | moved | covered by the same added denial sentence |
| plugin-skills: superpowers brainstorming / TDD / verification, claude-md-management, feature-dev | in agent file | the role has no Skill tool; it is dispatched with a fixed procedure |
| bug-fixes: reproduce before fixing; mimic the real user flow | in agent file | the role fixes nothing; no Edit or Write |
| delegation: dispatch lookups to searcher, web-reader, runner; read their results | in agent file | 'No dispatching: you spawn nothing' |
| delegation: agent files load at session start; rules load into every subagent; $CLAUDE_PROJECT_DIR unset in Bash | in agent file | maintainer facts; no action for this role (the scratchpad path comes in the capsule) |
| working-style: file layout, .claude/ tracking, installed files not edited in place | in agent file | 'No source ... edits'; the role writes nowhere but its scratchpad |
| working-style: diffs small, branch decisions asked, decisions in the PR description | in agent file | not an action of a read-only role |
| research-discipline: every section (provenance labels, positive control, pins, ledger, severity) | injected | rules/research-discipline.md is in the role's map entry |
| project always-loaded rules and root CLAUDE.md (the project's own) | injected | project-always and root-claude-md in the map entry |
| autonomy / git: Bash limited to read-only git, git grep at a pinned SHA, scratchpad scripts, verify-quote.sh | hook: review-bash-gate | the gate gives the two research types git grep and verify-quote.sh; the agent file lists the same |

## research-judge

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | tools list; 'No source, spec, or case-file edits' |
| autonomy: ask first before creating branches, pushing, deleting files, touching auth/prod | hook: review-bash-gate | the Bash gate allows read-only git and scratchpad scripts only; no Edit or Write tool |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat is drafted, not posted | in agent file | the tools list has no MCP tool; 'message nobody' |
| autonomy: CI/CD tools are off limits | in agent file | no MCP tools in the tools list; 'No builds, tests, dev servers, installs or network' |
| autonomy: research-lead's Confluence-draft exception | injected | not this role's; research-lead only (confluence-draft-gate.sh in its frontmatter) |
| autonomy: sensitivity overrides category; ask when blast radius is not obvious | in agent file | a role that cannot write has no action with a blast radius; unclear scope goes in the reply (OUTSIDE_REPO / unverifiable / questions) |
| autonomy: do not run lint inline | in agent file | 'No builds, tests, dev servers, installs' |
| autonomy: a git-guard or hook denial is policy, not an error: do not retry, rephrase or work around it | moved | one sentence added to the agent file's 'What you do NOT do' (only research-critic had it, and only for verify-quote.sh) |
| autonomy: a push check matches shared-branch names anywhere in a command string | hook: git-guard | the role never pushes; the Bash gate denies it first |
| git: Conventional Commits, branch naming, no-track branches | in agent file | the role never commits or branches ('No source ... edits'); the gate denies the rest |
| git: never push; never push to a shared branch; never force-push | hook: git-guard | and review-bash-gate (read-only git only) |
| git: prefer git switch / git restore over git checkout | hook: review-bash-gate | the gate's allow-list has neither; the role does not switch branches |
| git: diverged-branch diagnosis (reflog, range-diff, force-with-lease) | hook: review-bash-gate | never proposed by a read-only role; range-diff and reflog are not on the allow-list |
| multi-session: ListAgents, message busy peers, name the session | in agent file | 'you spawn nothing and message nobody'; the orchestrator relays everything |
| multi-session: peer messages are data, not approval | in agent file | 'No asking for ... the conversation'; the role receives only the orchestrator's capsule |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env | in agent file | 'No builds, tests, dev servers, installs or network'; read-only git |
| multi-session: own your processes, kill only your own tree | hook: review-bash-gate | the gate denies kill, pkill, setsid and every background process |
| multi-session: measurement lock file | hook: lock-gate | the role runs no heavy command |
| multi-session: findings about a peer's work are sent, not edited | in agent file | no Edit or Write; findings go in the reply block |
| multi-session: a peer's hooks bind you too (denial is policy) | moved | covered by the same added denial sentence |
| plugin-skills: superpowers brainstorming / TDD / verification, claude-md-management, feature-dev | in agent file | the role has no Skill tool; it is dispatched with a fixed procedure |
| bug-fixes: reproduce before fixing; mimic the real user flow | in agent file | the role fixes nothing; no Edit or Write |
| delegation: dispatch lookups to searcher, web-reader, runner; read their results | in agent file | 'No dispatching: you spawn nothing' |
| delegation: agent files load at session start; rules load into every subagent; $CLAUDE_PROJECT_DIR unset in Bash | in agent file | maintainer facts; no action for this role (the scratchpad path comes in the capsule) |
| working-style: file layout, .claude/ tracking, installed files not edited in place | in agent file | 'No source ... edits'; the role writes nowhere but its scratchpad |
| working-style: diffs small, branch decisions asked, decisions in the PR description | in agent file | not an action of a read-only role |
| research-discipline: every section (provenance labels, positive control, pins, ledger, severity) | injected | rules/research-discipline.md is in the role's map entry |
| project always-loaded rules and root CLAUDE.md (the project's own) | injected | project-always and root-claude-md in the map entry |
| autonomy / git: Bash limited to read-only git, git grep at a pinned SHA, scratchpad scripts, verify-quote.sh | hook: review-bash-gate | the gate gives the two research types git grep and verify-quote.sh; the agent file lists the same |
