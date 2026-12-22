#!/usr/bin/env bash
# harness-check-surface.sh — the checks for a project whose only surface is its test suite
# (2026-12-22). harness-check.sh § 5o sources it (ok, fail, check, FAILS, H, ROOT are then the
# caller's); run directly it is the seconds-long loop for that work and prints its own verdict.
# Sourced, it shares the caller's shell: variables start with SF, and no trap is set.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  SFALONE=1
  set -u
  H="$(cd "$(dirname "$0")/.." && pwd -P)"
  ROOT="$(cd "${CLAUDE_PROJECT_DIR:-$H/..}" 2>/dev/null && pwd -P || printf '%s' "${CLAUDE_PROJECT_DIR:-$H/..}")"
  FAILS=0
  ok()   { echo "  PASS  $1"; }
  fail() { echo "  FAIL  $1"; FAILS=$((FAILS + 1)); }
  check() { # check <description> <command...>
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else fail "$desc"; fi
  }
else
  SFALONE=0
fi

# ---- part 5: lock-gate's default list covers non-JavaScript stacks ----
SFT=$(mktemp -d); mkdir -p "$SFT/.claude/runs" "$SFT/.claude/hooks/lib"; cp "$H/hooks/lib/project-config.cjs" "$SFT/.claude/hooks/lib/"
printf 'owner_session: X\nowner_name: peer\nexpected_end: 2099-01-01T00:00:00Z\n' > "$SFT/.claude/runs/MEASUREMENT-IN-PROGRESS.md"
sfgate() { # sfgate <command>: what the gate prints for another session's Bash command
  node -e 'process.stdout.write(JSON.stringify({session_id:"Y",tool_name:"Bash",tool_input:{command:process.argv[1]}}))' "$1" \
    | CLAUDE_PROJECT_DIR="$SFT" bash "$H/hooks/lock-gate.sh" 2>/dev/null
}
for SFC in 'dotnet build X.sln' 'dotnet test --no-build' 'go test ./...' 'cargo build --release' './gradlew assemble' \
           'mvn -q verify' 'pytest tests' 'python -m pytest' 'pip install -r r.txt' 'uv sync' 'poetry install' \
           'CI=1 pytest -q' 'JAVA_OPTS="-Xmx2g -Xss1m" gradle build' 'cd api && tox' 'cd api; nox' $'cd api\nmvnw package'; do
  case "$(sfgate "$SFC")" in *'"ask"'*) ok "lock-gate default asks about: ${SFC//$'\n'/\\n}" ;; *) fail "lock-gate default does not ask about: ${SFC//$'\n'/\\n}" ;; esac
done
for SFC in 'dotnet --version' 'go env' 'cargo --version' 'cat pytest.ini' 'ls gradle' 'npm test' \
           'grep -r pytest src' 'cat gradle.properties' 'ls ./gradle/wrapper'; do
  [ -z "$(sfgate "$SFC")" ] && ok "lock-gate default leaves alone: $SFC" || fail "lock-gate default asks about: $SFC"
done
rm -rf "$SFT"

# ---- part 6: the doctor shows every FAIL line ----
if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]; then
  SFT=$(mktemp -d); git -C "$SFT" init -q; bash "$ROOT/install.sh" "$SFT" >/dev/null 2>&1
  sfdoctor() { # sfdoctor <passes before the FAIL> <passes after it>: --doctor over a stub harness-check
    { printf 'for i in $(seq %s); do echo "  PASS  p"; done\n' "$1"; echo 'echo "  FAIL  zz-surface"'
      printf 'for i in $(seq %s); do echo "  PASS  p"; done\n' "$2"; echo 'echo "harness-check: 1 FAILURE(S)"; exit 1'; } > "$SFT/.claude/scripts/harness-check.sh"
    SFO=$(bash "$ROOT/install.sh" --doctor "$SFT" 2>&1); SFRC=$?
    [ "$SFRC" = 1 ] && [ "$(printf '%s\n' "$SFO" | grep -c 'FAIL  zz-surface')" = 1 ] \
      && [ "$(printf '%s\n' "$SFO" | tail -1)" = "harness-check: 1 FAILURE(S)" ]
  }
  check "install --doctor prints a FAIL line far above the verdict, once, and keeps the verdict and exit code" sfdoctor 1 10
  check "install --doctor prints a FAIL line among the last lines only once" sfdoctor 10 1
  rm -rf "$SFT"
else
  echo "  SKIP  install --doctor FAIL lines (source repo only)"
fi

# ---- part 7: stale texts ----
{ grep -qF 'vendor/js-yaml.min.cjs' "$H/rules/delegation.md" && ! grep -qF 'node_modules/js-yaml' "$H/rules/delegation.md"; } \
  && ok "delegation.md: the quote hook uses the vendored js-yaml" || fail "delegation.md does not name vendor/js-yaml.min.cjs, or still names node_modules/js-yaml"
check "planner.md globs every rule, packs and project rules included" grep -qF '.claude/rules/**/*.md' "$H/agents/planner.md"
sed -n '/^## Branch policy/,/^## Team protocol/p' "$H/guides/ai-workflow.md" | grep -qF 'shared_branches' \
  && ok "ai-workflow.md § Branch policy reads shared_branches" || fail "ai-workflow.md § Branch policy does not read shared_branches"

# ---- part 8: no .NET pack, and when to look again ----
sed -n '/^## Packs/,/^## Hooks/p' "$H/guides/harness-maintenance.md" | tr '\n' ' ' | sed 's/  */ /g' | grep -qF 'second .NET project' \
  && ok "harness-maintenance.md § Packs says when to revisit a .NET pack" || fail "harness-maintenance.md § Packs has no 'second .NET project' line"

if [ "$SFALONE" = 1 ]; then
  echo
  if [ "$FAILS" -eq 0 ]; then echo "surface: ALL GREEN"; exit 0; fi
  echo "surface: $FAILS FAILURE(S)"; exit 1
fi
