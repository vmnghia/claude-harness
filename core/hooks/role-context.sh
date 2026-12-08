#!/usr/bin/env bash
# role-context.sh <chunk> — SubagentStart, registered four times (chunks 1-4). Injects the dispatched
# role's files from hooks/role-context.json as additionalContext; the logic is lib/role-context.cjs.
# Never blocks a dispatch: no node, or no lib/role-context.cjs → no output, exit 0.
command -v node >/dev/null 2>&1 || exit 0
[ -f "$(dirname "$0")/lib/role-context.cjs" ] || exit 0
exec node "$(dirname "$0")/lib/role-context.cjs" "$1"
