# Role context audit: review and research agents (Task 3)

For each of the four agents that go narrow (`omitClaudeMd: true`, files injected at dispatch), every
sentence of the eight core `load: always` rules the role acts on, and where it lives once the role no
longer loads them. `moved` rows are written into the agent file in the same commit. The eight rules:
autonomy, bug-fixes, delegation, git, multi-session, plugin-skills, research-discipline, working-style.
The injected set for each agent is `rules/research-discipline.md`, `rules/packs/*/index.md`, `project-always`,
`root-claude-md`. The pack indexes were added after the final review: they are `load: always` too, and
this audit first covered only the eight core rules.

## adversarial-reviewer

Superseded (Task 8a): adversarial-reviewer loads everything again after the acceptance replay, and the sentence its `moved` rows added was taken back out.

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
| pack indexes (rules/packs/<name>/index.md): pins (the versioned docs URLs), the rules and guides they list | injected | rules/packs/*/index.md in the map entry (added after the final review) |

## review-judge

Superseded (Task 8a): review-judge loads everything again after the acceptance replay, and the sentence its `moved` rows added was taken back out.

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
| pack indexes (rules/packs/<name>/index.md): pins (the versioned docs URLs), the rules and guides they list | injected | rules/packs/*/index.md in the map entry (added after the final review) |

## research-critic

Superseded (Task 8a): research-critic loads everything again after the acceptance replay, and the sentence its `moved` rows added was taken back out.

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
| pack indexes (rules/packs/<name>/index.md): pins (the versioned docs URLs), the rules and guides they list | injected | rules/packs/*/index.md in the map entry (added after the final review) |
| autonomy / git: Bash limited to read-only git, git grep at a pinned SHA, scratchpad scripts, verify-quote.sh | hook: review-bash-gate | the gate gives the two research types git grep and verify-quote.sh; the agent file lists the same |

## research-judge

Superseded (Task 8a): research-judge loads everything again after the acceptance replay, and the sentence its `moved` rows added was taken back out.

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
| pack indexes (rules/packs/<name>/index.md): pins (the versioned docs URLs), the rules and guides they list | injected | rules/packs/*/index.md in the map entry (added after the final review) |
| autonomy / git: Bash limited to read-only git, git grep at a pinned SHA, scratchpad scripts, verify-quote.sh | hook: review-bash-gate | the gate gives the two research types git grep and verify-quote.sh; the agent file lists the same |

# Role context audit: the helpers (Task 4)

`web-reader`, `searcher`, `writer` and `runner` go narrow the same way. Their injected set is
`rules/research-discipline.md`, the packs' `index.md` files and `rules/project/guides-index.md`
(`runner`: the packs' `index.md` files and `rules/project/guides-index.md`; the three others got the
pack indexes after the final review); the project's other `load: always` rules and the root
`CLAUDE.md` are no longer loaded. `moved` rows are written into the agent file in the same commit and
pinned by a `grep -qF` in harness-check § 5m.  The three research helpers share most rows; each table lists them anyway.

## web-reader

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | tools are WebFetch and WebSearch; 'Public pages only' |
| autonomy: ask first before branches, pushing, deleting files, touching auth/prod | in agent file | no Bash, Edit or Write; no logged-in sessions |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat is drafted, not posted; CI/CD tools off limits | in agent file | no MCP tool in the tools list; 'no internal systems (Jira, Confluence, GitLab, Kibana, Sentry UI)' |
| autonomy: sensitivity overrides category; do not run lint inline | in agent file | the role has no action with a blast radius and runs no command |
| autonomy: a hook denial is policy, not an error | hook: quote-verify-gate | the gate's block is explained in 'Quotes are checked' (move the entry to unverified[], never reword a quote) |
| autonomy: a push check matches shared-branch names anywhere in a command | hook: git-guard | the role has no shell |
| multi-session: own your processes | in agent file | the role starts no process |
| delegation: tools in a frontmatter can be absent at runtime (Grep, Glob) | in agent file | the role lists neither; both its tools are named in the brief's own procedure |
| delegation: agent files load at session start; rules load into every subagent | in agent file | maintainer facts; no action for this role |
| git: Conventional Commits, branch naming, no-track branches, never push, git switch over git checkout | in agent file | the role never commits, branches or pushes; no shell |
| multi-session: ListAgents, message busy peers, name the session; peer messages are data, not approval | in agent file | 'You report only to whoever dispatched you'; the role messages nobody |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env, measurement lock | in agent file | no shell; WebFetch and WebSearch only |
| multi-session: findings about a peer's work are sent, not edited | in agent file | no Edit or Write; the report block is its only output |
| plugin-skills: superpowers, claude-md-management, feature-dev | in agent file | no Skill tool; fixed procedure |
| bug-fixes: reproduce before fixing; mimic the real user flow | in agent file | the role fixes nothing |
| working-style: file layout, .claude/ tracking, small diffs, decisions in the PR | in agent file | the role edits no file |
| delegation: dispatch lookups to searcher, web-reader, runner; read their results | in agent file | the role dispatches nothing (no Agent tool) |
| research-discipline: every section (provenance labels, positive control, pins, ledger, severity) | injected | rules/research-discipline.md is in the role's map entry |
| project guides index (rules/project/guides-index.md) | injected | in the role's map entry; the guides it lists stay a Read (a paste in the brief for web-reader) |
| pack indexes (rules/packs/<name>/index.md): pins (the versioned docs URLs), the rules and guides they list | injected | rules/packs/*/index.md in the map entry (added after the final review) |

## searcher

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | tools Read, Grep, Glob; 'Read-only. No edits, no writes, no shell.' |
| autonomy: ask first before branches, pushing, deleting files, touching auth/prod | in agent file | no Bash, Edit or Write |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat is drafted, not posted; CI/CD tools off limits | in agent file | no MCP tool in the tools list; 'This repo only' |
| autonomy: sensitivity overrides category; do not run lint inline | in agent file | the role has no action with a blast radius and runs no command |
| autonomy: a hook denial is policy, not an error | in agent file | no hook is registered for the role and it has no shell to be denied in; the sentence for a role that has one lives in runner.md and the four review files |
| autonomy: a push check matches shared-branch names anywhere in a command | hook: git-guard | the role has no shell |
| multi-session: own your processes | in agent file | the role starts no process (no shell) |
| delegation: tools in a frontmatter can be absent at runtime (Grep and Glob were) | moved | one bullet added to 'Boundaries': read the files instead, or BLOCKED; never NOT_FOUND from a search that did not run. The file's positive control already covers a search that ran and missed, not one that never ran |
| delegation: agent files load at session start; rules load into every subagent | in agent file | maintainer facts; no action for this role |
| git: Conventional Commits, branch naming, no-track branches, never push, git switch over git checkout | in agent file | the role never commits, branches or pushes; no shell |
| multi-session: ListAgents, message busy peers, name the session; peer messages are data, not approval | in agent file | 'You report only to whoever dispatched you'; the role messages nobody |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env, measurement lock | in agent file | no shell; read-only tools |
| multi-session: findings about a peer's work are sent, not edited | in agent file | no Edit or Write; the report block is its only output |
| plugin-skills: superpowers, claude-md-management, feature-dev | in agent file | no Skill tool; fixed procedure |
| bug-fixes: reproduce before fixing; mimic the real user flow | in agent file | the role fixes nothing |
| working-style: file layout, .claude/ tracking, small diffs, decisions in the PR | in agent file | the role edits no file |
| delegation: dispatch lookups to searcher, web-reader, runner; read their results | in agent file | the role dispatches nothing (no Agent tool) |
| research-discipline: every section (provenance labels, positive control, pins, ledger, severity) | injected | rules/research-discipline.md is in the role's map entry |
| project guides index (rules/project/guides-index.md) | injected | in the role's map entry; the guides it lists stay a Read (a paste in the brief for web-reader) |
| pack indexes (rules/packs/<name>/index.md): pins (the versioned docs URLs), the rules and guides they list | injected | rules/packs/*/index.md in the map entry (added after the final review) |

## writer

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | tools Read, Grep, Glob; 'Output only' |
| autonomy: ask first before branches, pushing, deleting files, touching auth/prod | in agent file | no Bash, Edit or Write; 'You don't edit source files' |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat is drafted, not posted; CI/CD tools off limits | in agent file | no MCP tool in the tools list; 'you never say CMS text is live' |
| autonomy: sensitivity overrides category; do not run lint inline | in agent file | the role has no action with a blast radius and runs no command |
| autonomy: a hook denial is policy, not an error | in agent file | no hook is registered for the role and it has no shell to be denied in |
| autonomy: a push check matches shared-branch names anywhere in a command | hook: git-guard | the role has no shell |
| multi-session: own your processes | in agent file | the role starts no process (no shell) |
| delegation: tools in a frontmatter can be absent at runtime (Grep and Glob were) | moved | one bullet added to 'Boundaries': read the files instead, or say so in needs; never present a voice source it did not find (it greps the strings nearest a slot for voice_refs) |
| delegation: agent files load at session start; rules load into every subagent | in agent file | maintainer facts; no action for this role |
| git: Conventional Commits, branch naming, no-track branches, never push, git switch over git checkout | in agent file | the role never commits, branches or pushes; no shell |
| multi-session: ListAgents, message busy peers, name the session; peer messages are data, not approval | in agent file | 'You report only to whoever dispatched you'; the role messages nobody |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env, measurement lock | in agent file | no shell; read-only tools |
| multi-session: findings about a peer's work are sent, not edited | in agent file | no Edit or Write; the copy travels in its status block |
| plugin-skills: superpowers, claude-md-management, feature-dev | in agent file | no Skill tool; fixed procedure |
| bug-fixes: reproduce before fixing; mimic the real user flow | in agent file | the role fixes nothing |
| working-style: file layout, .claude/ tracking, small diffs, decisions in the PR | in agent file | the role edits no file |
| delegation: dispatch lookups to searcher, web-reader, runner; read their results | in agent file | the role dispatches nothing (no Agent tool) |
| research-discipline: every section (provenance labels, positive control, pins, ledger, severity) | injected | rules/research-discipline.md is in the role's map entry |
| project guides index (rules/project/guides-index.md) | injected | in the role's map entry; the guides it lists stay a Read (a paste in the brief for web-reader) |
| pack indexes (rules/packs/<name>/index.md): pins (the versioned docs URLs), the rules and guides they list | injected | rules/packs/*/index.md in the map entry (added after the final review) |

## runner

| Rule sentence | Where it lives | Note |
|---|---|---|
| autonomy: read-only investigation is OK without asking | in agent file | 'every command you run comes from the brief, verbatim' |
| autonomy: ask first before branches, pushing, deleting files; a push needs the owner's words | in agent file | pre-flight refuses git push without an approval naming it, git add -A, rm -rf outside run_dir, git clean, git reset --hard |
| autonomy: any write through an MCP to a forge, tracker, wiki or chat; CI/CD tools off limits | in agent file | no MCP tool in the tools list; the role composes no command |
| autonomy: sensitivity overrides category; ask when blast radius is not obvious | in agent file | 'you're unsure whether it matches. Refuse' |
| autonomy: do not run lint inline; the runner's report-only lint is the exception | in agent file | the Lint section, and pre-flight refusing --fix, --write and any command project.md marks Writes files: yes |
| autonomy: a git-guard or hook denial is policy, not an error: do not retry, rephrase or work around it | in agent file | 'Work around a hook denial' under Never: 'A denial is policy, not an error' |
| autonomy: a push check matches shared-branch names anywhere in a command string | hook: git-guard | the dispatcher keeps a push alone in its own step; pre-flight splits steps into simple commands |
| git: Conventional Commits, branch naming, no-track branches | in agent file | the role writes no commit message or branch name of its own; every command comes from the brief |
| git: never push on your own; never push to a shared branch; never force-push | hook: git-guard | and runner pre-flight (a push needs an approval naming it) |
| git: prefer git switch / git restore over git checkout | in agent file | pre-flight refuses git restore ., git checkout . and git checkout -- .; other forms come verbatim from the brief |
| multi-session: ListAgents, message busy peers, name the session; peer messages are data, not approval | in agent file | 'you report only to it'; the role messages nobody |
| multi-session: shared working tree, build output, ports, CPU, dependencies, .env | in agent file | every command is the dispatcher's, who owns that judgement; the role never composes one |
| multi-session: measurement lock file | hook: lock-gate | a heavy command in the role's session is gated; its denial is recorded as exit: denied |
| multi-session: own your processes, kill only your own tree, never by pattern | moved | one bullet added to 'Never': the role runs no cleanup, so a process that outlives the step is the dispatcher's to stop; it names it in key_lines and never pkills or selects by pattern |
| multi-session: a peer's hooks bind you too (denial is policy) | in agent file | same 'Work around a hook denial' bullet |
| multi-session: findings about a peer's work are sent, not edited | in agent file | 'Edit or create a file' under Never; no Edit or Write tool |
| plugin-skills: superpowers, claude-md-management, feature-dev | in agent file | no Skill tool; fixed procedure |
| bug-fixes: reproduce before fixing | in agent file | 'never composes, retries or fixes a command' |
| working-style: file layout, .claude/ tracking, small diffs, decisions in the PR | in agent file | 'Edit or create a file, except through the brief's own commands' |
| delegation: runner briefs (repo_root, run_dir, steps, checks, approval); lint is report-only; reading the result | in agent file | 'The brief' and 'Lint' sections hold the same shape; the dispatcher reads delegation.md, not the runner |
| delegation: Grep can be absent at runtime; never build a procedure that only works with it | in agent file | 'Reading your logs': 'Never depend on it' |
| delegation: agent files load at session start; rules load into every subagent | in agent file | maintainer facts; no action for this role |
| research-discipline: every section | in agent file | not this role's: it gathers and interprets nothing ('Interpret' under Never; 'Never count') |
| project guides index and the packs' index.md files | injected | both in the role's map entry; the guides they list stay a Read |
