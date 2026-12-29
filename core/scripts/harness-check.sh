#!/usr/bin/env bash
# Harness self-check — run after any change to the harness.
# Hook integrity + deny/allow matrices (in sandboxed temp repos, so results don't depend on your
# branch or your project.md), config validity, doc drift and dead links, and the contract linters
# between agent files and guides/ai-workflow.md + guides/research-workflow.md.
# Runs from an installed harness (<repo>/.claude/scripts/) or from the harness repo (core/scripts/).
# Exit 0 = all green; exit 1 = at least one FAIL (each is printed).

set -u
H="$(cd "$(dirname "$0")/.." && pwd -P)"                   # the harness dir: <repo>/.claude or core/
# the project root (specs, .mcp.json). Physical paths, like the Node scripts see them: a repo reached
# through a symlink broke the eslint-summary checks (2026-11-06)
ROOT="$(cd "${CLAUDE_PROJECT_DIR:-$H/..}" 2>/dev/null && pwd -P || printf '%s' "${CLAUDE_PROJECT_DIR:-$H/..}")"
GUARD="$H/hooks/git-guard.sh"
CTX="$H/hooks/session-context.sh"
HM="$H/guides/harness-maintenance.md"   # the hooks table, loading classes and pack mechanics left CLAUDE.md for it (2026-12-08)
FAILS=0

ok()   { echo "  PASS  $1"; }
fail() { echo "  FAIL  $1"; FAILS=$((FAILS + 1)); }
# Packs (2026-12-02). In the source repo every pack is "on" and its files live under packs/<name>/;
# in an install they are in $H and the manifest's `packs` line says which were installed (no line = a
# pre-packs install = all). Checks over pack content use these so they follow what is installed.
PACK_SRC=0; [ "$H" = "$ROOT/core" ] && [ -d "$ROOT/packs" ] && PACK_SRC=1
PACK_MANIFEST="$H/.harness-manifest"
pack_on() { # pack_on <name>: is the pack present here?
  [ "$PACK_SRC" = 1 ] && return 0
  local line; line=$(grep -m1 -E '^packs( |$)' "$PACK_MANIFEST" 2>/dev/null) || return 0
  case " ${line#packs} " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}
pf() { # pf <name> <rel>: path of a pack file
  if [ "$PACK_SRC" = 1 ]; then printf '%s' "$ROOT/packs/$1/$2"; else printf '%s' "$H/$2"; fi
}
pskip() { echo "  SKIP  $1 (pack $2 not installed)"; } # pskip <desc> <name>
# eslint-summary.cjs is the node-ts pack's (2026-12-02) and installs at .claude/scripts/. It takes the
# project root from its own place (scripts/../..), so its fixtures put their files under that root, ESR.
ES=$(pf node-ts scripts/eslint-summary.cjs); ESR=$(cd "$(dirname "$ES")/../.." 2>/dev/null && pwd -P)
# Milliseconds on a monotonic clock. Timing checks must not use $SECONDS or date: WSL2 steps the
# wall clock forward to resync, and a 2.06 s hook run read as 5.3 s wall time (measured 2026-10-27,
# 2 of 30 runs), which failed the session-context check below with nothing slow.
mono_ms() { node -e 'process.stdout.write(String(process.hrtime.bigint() / 1000000n))'; }
check() { # check <description> <command...>
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else fail "$desc"; fi
}

echo "== 1. Hook integrity =="
check "git-guard.sh exists+executable" test -x "$GUARD"
check "session-context.sh exists+executable" test -x "$CTX"
check "git-guard.sh bash syntax" bash -n "$GUARD"
check "session-context.sh bash syntax" bash -n "$CTX"

echo "== 2. git-guard matrix (sandboxed) =="
SANDBOX=$(mktemp -d)
SANDBOX2=$(mktemp -d)   # a second repo, on shared `main`, for `git -C` and input-cwd cases
trap 'rm -rf "$SANDBOX" "$SANDBOX2"' EXIT
git -C "$SANDBOX2" init -q -b main
git -C "$SANDBOX" init -q
git -C "$SANDBOX" config user.email hc@local
git -C "$SANDBOX" config user.name harness-check

guard() { # guard <expected-exit> <branch-context-label> <command-string>
  local expect="$1" label="$2" cmd="$3" got
  printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$cmd" \
    | (cd "$SANDBOX" && CLAUDE_PROJECT_DIR="$SANDBOX" "$GUARD") >/dev/null 2>&1
  got=$?
  if [ "$got" -eq "$expect" ]; then
    ok "[$label] '$cmd' → exit $got"
  else
    fail "[$label] '$cmd' → exit $got (expected $expect)"
  fi
}

git -C "$SANDBOX" switch -qc feature/hc-test
guard 0 feature "ls -la"
guard 0 feature "git status"
guard 0 feature "git commit -m x"
guard 0 feature "git push origin feature/hc-test"
guard 0 feature "git push --force-with-lease origin feature/hc-test"
guard 2 feature "git push --force origin feature/hc-test"
guard 2 feature "git push -f origin feature/hc-test"
guard 2 feature "cd /tmp && git push -f origin foo"
guard 2 feature "git commit --no-verify -m x"
guard 2 feature "git push --no-verify origin feature/hc-test"
guard 2 feature "git push origin stable"
guard 2 feature "git push origin HEAD:release/0.0.1"
guard 2 feature "git push origin develop"
guard 2 feature "git push origin staging"
# Global options between `git` and the subcommand must not hide it (2026-10-26).
guard 0 feature "git -C . push origin feature/hc-test"
guard 2 feature "git -C . push origin develop"
guard 2 feature "git -c core.x=y push --force origin feature/hc-test"
guard 2 feature "git --no-pager push -f origin feature/hc-test"
guard 2 feature "git -C . commit --no-verify -m x"
# The branch is the one in the repo git acts on: the -C target, else the input cwd.
guard 2 feature "git -C $SANDBOX2 commit -m x"
guard 0 feature "git -C $SANDBOX2 log --oneline"
printf '{"tool_name":"Bash","cwd":"%s","tool_input":{"command":"git commit -m x"}}' "$SANDBOX2" \
  | (cd "$SANDBOX" && CLAUDE_PROJECT_DIR="$SANDBOX" "$GUARD") >/dev/null 2>&1
[ $? -eq 2 ] && ok "[feature] commit with input cwd on shared main → exit 2" || fail "[feature] commit with input cwd on shared main → expected exit 2"

git -C "$SANDBOX" switch -qc master
guard 2 shared "git commit -m x"
guard 2 shared "git push origin some-feature"
guard 2 shared "git -C . commit -m x"
guard 2 shared "git -c user.name=x commit -m x"
guard 2 shared "git --no-pager push origin some-feature"
git -C "$SANDBOX2" switch -qc feature/other
guard 0 shared "git -C $SANDBOX2 commit -m x"   # commits to SANDBOX2's feature branch

git -C "$SANDBOX" commit -q --allow-empty -m seed
git -C "$SANDBOX" checkout -q --detach
guard 2 detached "git push origin stable"     # target rule still applies
guard 0 detached "git commit -m x"            # on-branch rules fail-open

# malformed / empty input must fail-open (allow)
printf 'not-json' | "$GUARD" >/dev/null 2>&1 && ok "malformed JSON → allow" || fail "malformed JSON → allow"
printf '' | "$GUARD" >/dev/null 2>&1 && ok "empty input → allow" || fail "empty input → allow"

# Shared branches from project.md (`shared_branches`, globs) replace the default list.
mkdir -p "$SANDBOX/.claude"
printf '# P\n\n```json harness\n{"shared_branches": ["trunk", "rel-*"]}\n```\n' > "$SANDBOX/.claude/project.md"
git -C "$SANDBOX" switch -qc feature/cfg
guard 2 config "git push origin rel-9"
guard 0 config "git push origin main"
git -C "$SANDBOX" switch -qc trunk
guard 2 config-shared "git commit -m x"
printf '```json harness\n{bad json\n```\n' > "$SANDBOX/.claude/project.md"
git -C "$SANDBOX" switch -qc main
guard 2 config-broken "git commit -m x"    # unparseable project.md → default list (main is shared)
check "hooks/lib/project-config.cjs exists" test -f "$H/hooks/lib/project-config.cjs"

echo "== 2c. sentry-read-gate matrix =="
SGATE="$H/hooks/sentry-read-gate.sh"
check "sentry-read-gate.sh exists+executable" test -x "$SGATE"
check "sentry-read-gate.sh bash syntax" bash -n "$SGATE"
sgate() { # sgate <expected-exit> <catalog tool name>
  local expect="$1" name="$2" got
  printf '{"tool_name":"mcp__sentry__execute_sentry_tool","tool_input":{"name":"%s","arguments":{}}}' "$name" \
    | "$SGATE" >/dev/null 2>&1
  got=$?
  if [ "$got" -eq "$expect" ]; then ok "[sentry] '$name' → exit $got"; else fail "[sentry] '$name' → exit $got (expected $expect)"; fi
}
sgate 0 get_issue_tag_values
sgate 0 get_issue_breadcrumbs
sgate 2 update_project
sgate 2 delete_alert_rule
sgate 2 create_dsn
sgate 2 get_issue_tag_values_x   # exact match only, no prefix match
# fail-closed, unlike git-guard: an unidentifiable operation is denied
printf 'not-json' | "$SGATE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "[sentry] malformed JSON → deny" || fail "[sentry] malformed JSON → deny"
printf '' | "$SGATE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "[sentry] empty input → deny" || fail "[sentry] empty input → deny"
printf '{"tool_input":{}}' | "$SGATE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "[sentry] missing name → deny" || fail "[sentry] missing name → deny"
check "sentry-read-gate registered in settings" grep -q "sentry-read-gate.sh" "$H/settings.json"

echo "== 2d. confluence-draft-gate matrix =="
CGATE="$H/hooks/confluence-draft-gate.sh"
check "confluence-draft-gate.sh exists+executable" test -x "$CGATE"
check "confluence-draft-gate.sh bash syntax" bash -n "$CGATE"
cgate() { # cgate <expected-exit> <label> <tool short name> <tool_input JSON>
  local expect="$1" label="$2" got
  printf '{"tool_name":"mcp__plugin_atlassian_atlassian__%s","tool_input":%s}' "$3" "$4" \
    | "$CGATE" >/dev/null 2>&1
  got=$?
  if [ "$got" -eq "$expect" ]; then ok "[confluence] $label → exit $got"; else fail "[confluence] $label → exit $got (expected $expect)"; fi
}
cgate 0 "create page draft"            createConfluenceContent '{"contentType":"page","draft":true,"title":"t","parent":{}}'
cgate 0 "create blogpost draft"        createConfluenceContent '{"contentType":"blogpost","draft":true,"title":"t","parent":{}}'
cgate 2 "create page draft:false"      createConfluenceContent '{"contentType":"page","draft":false,"title":"t","parent":{}}'
cgate 2 "create page, draft missing"   createConfluenceContent '{"contentType":"page","title":"t","parent":{}}'
cgate 2 "create page draft:\"true\""   createConfluenceContent '{"contentType":"page","draft":"true","title":"t","parent":{}}'
cgate 2 "create whiteboard draft"      createConfluenceContent '{"contentType":"whiteboard","draft":true,"title":"t","parent":{}}'
cgate 0 "update draft"                 updateConfluenceContent '{"contentId":"1","draft":true,"body":{}}'
cgate 2 "update published"             updateConfluenceContent '{"contentId":"1","body":{}}'
cgate 2 "update draft + ownerId"       updateConfluenceContent '{"contentId":"1","draft":true,"ownerId":"x"}'
cgate 2 "other write tool"             executeWrite '{"name":"createConfluencePage","draft":true}'
printf 'not-json' | "$CGATE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "[confluence] malformed JSON → deny" || fail "[confluence] malformed JSON → deny"
printf '' | "$CGATE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "[confluence] empty input → deny" || fail "[confluence] empty input → deny"

echo "== 2e. lock-gate matrix (2026-10-21) =="
# Asks before a heavy command when ANOTHER session holds the measurement lock. Owner = caller's
# session_id equals the lock's owner_session (subagents carry the parent's id). Fail-open on errors.
LG="$H/hooks/lock-gate.sh"
check "lock-gate.sh exists+executable" test -x "$LG"
check "lock-gate.sh bash syntax" bash -n "$LG"
LGT=$(mktemp -d); mkdir -p "$LGT/.claude/runs" "$LGT/.claude/hooks/lib"; cp "$H/hooks/lib/project-config.cjs" "$LGT/.claude/hooks/lib/"
LOCKF="$LGT/.claude/runs/MEASUREMENT-IN-PROGRESS.md"
lgcfg() { if [ -n "$1" ]; then printf '# p\n\n```json harness\n{"heavy_commands": %s}\n```\n' "$1" > "$LGT/.claude/project.md"; else rm -f "$LGT/.claude/project.md"; fi; }
iso() { MIN="$1" OFF="${2:-0}" node -e 'const off=Number(process.env.OFF||0);const d=new Date(Date.now()+Number(process.env.MIN)*60000);if(!off){console.log(d.toISOString());process.exit()}
  const l=new Date(d.getTime()+off*60000),p=n=>String(n).padStart(2,"0");console.log(`${l.getUTCFullYear()}-${p(l.getUTCMonth()+1)}-${p(l.getUTCDate())}T${p(l.getUTCHours())}:${p(l.getUTCMinutes())}:00+${p(off/60)}:00`)'; }   # numbers via env: node reads a leading '-120' argument as an option
mklock() { # mklock <owner_session|-> <expected_end|-> — writes the lock file; '-' omits the line
  { echo "# MEASUREMENT IN PROGRESS"; echo "- **What:** fixture build timing"; echo "owner_name: peer-session"
    [ "$1" != "-" ] && printf 'owner_session: %s\n' "$1"; [ "$2" != "-" ] && echo "expected_end: $2"; } > "$LOCKF"; }
LGOUT=""
lg() { # lg <allow|ask> <label> <session_id> <agent_id|-> <command> [raw-stdin]
  local exp="$1" label="$2" in got
  if [ -n "${6:-}" ]; then in="$6"; else
    in=$(node -e 'const [s,a,c]=process.argv.slice(1);const j={session_id:s,permission_mode:"default",tool_name:"Bash",tool_input:{command:c}};if(a!=="-")j.agent_id=a;process.stdout.write(JSON.stringify(j))' "$3" "$4" "$5"); fi
  LGOUT=$(printf '%s' "$in" | CLAUDE_PROJECT_DIR="$LGT" "$LG" 2>/dev/null); local rc=$?
  if [ -z "$LGOUT" ] && [ "$rc" -eq 0 ]; then got=allow
  elif printf '%s' "$LGOUT" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>process.exit(JSON.parse(s).hookSpecificOutput.permissionDecision==="ask"?0:1))' 2>/dev/null; then got=ask
  else got="other(rc=$rc)"; fi
  [ "$got" = "$exp" ] && ok "[$label] → $got" || fail "[$label] → $got (expected $exp)"
}
has() { printf '%s' "$LGOUT" | grep -qF -- "$1"; }
lgcfg ""; rm -f "$LOCKF"
lg allow "a no lock → allow"                                 X - "yarn build"
mklock X "$(iso 30)"
lg allow "b lock, non-heavy command → allow"                 Y - "ls -la"
lg allow "c owner's own heavy command → allow"               X - "yarn build"
lg allow "d owner's subagent (agent_id set) → allow"         X agentA "yarn build"
lg ask   "e foreign heavy command → ask"                     Y - "yarn build"
{ has "peer-session" && has "Only the session named peer-session" && has "fixture build timing"; } && ok "[e] reason names the owner and what's measured" || fail "[e] reason incomplete: $LGOUT"
mklock - "$(iso 30)"
lg ask   "f lock without owner_session → ask, even its writer" X - "yarn build"
mklock X "$(iso -120)"
lg ask   "g stale lock (Z) → ask"                            Y - "yarn build"
has "STALE" && ok "[g] reason says STALE" || fail "[g] no STALE in: $LGOUT"
mklock X -
lg ask   "h no expected_end → ask"                           Y - "yarn build"
{ has "end unknown" && ! has "STALE"; } && ok "[h] 'end unknown', not STALE" || fail "[h] reason: $LGOUT"
lg allow "i malformed stdin → allow (fail-open)"             - - - '{not json'
mklock X "$(iso 30)"; lgcfg '["my-perf\\.sh"]'
lg ask   "j project heavy_commands: custom script → ask"     Y - "bash my-perf.sh"
lg allow "j project list replaces the default: yarn build → allow" Y - "yarn build"
lgcfg ""
lg ask   "k whole-string match: a commit message naming yarn build → ask" Y - 'git commit -m "yarn build fix"'
printf '# L\nowner_name: peer-session\nowner_session: X  \r\nexpected_end: %s\n' "$(iso 30)" > "$LOCKF"
lg allow "l owner_session with trailing spaces + CR still matches" X - "yarn build"
mklock X "$(iso 30)"; lgcfg '["(bad", "yarn build"]'
lg ask   "m an invalid regex entry is skipped, the rest still apply" Y - "yarn build"
lgcfg ""; mklock X "$(iso 30 420)"
lg ask   "n +07:00 end 30 min ahead → ask"                   Y - "yarn build"
has "STALE" && fail "[n] +07:00 end in the future reported STALE" || ok "[n] +07:00 end in the future is not stale"
printf '# L\n- owner_session: <your id here>\nowner_name: peer-session\nowner_session: X\nexpected_end: %s\n' "$(iso 30)" > "$LOCKF"
lg allow "o two owner_session lines: the matching one counts (owner not asked)" X - "yarn build"
lg ask   "o two owner_session lines: a non-owner is still asked" Y - "yarn build"
has "If you hold this lock, set" && fail "[o] ask text still invites setting owner_session" || ok "[o] ask text no longer invites setting owner_session"
{ has "Only the session named" && has "ask the user"; } && ok "[o] ask text is identity-tied and points at the user" || fail "[o] ask text: $LGOUT"
mklock X "$(iso 30)"
lg ask   "q bare yarn (install) → ask"                       Y - "yarn"
lg ask   "q npm i → ask"                                     Y - "npm i"
lg ask   "q yarn add x → ask"                                Y - "yarn add lodash"
lg allow "q yarn --version is not an install"                Y - "yarn --version"
rm -rf "$LGT"

node -e 'const s=require(process.argv[1]);process.exit(s.hooks.PreToolUse.some(g=>g.matcher==="Bash"&&g.hooks.some(h=>/lock-gate\.sh/.test(h.command)))?0:1)' "$H/settings.json" \
  && ok "settings.json registers lock-gate.sh in the Bash group" || fail "settings.json doesn't register lock-gate.sh"
PTPL="$ROOT/project-template/project.md"
[ "$H" = "$ROOT/core" ] && { grep -qF '"heavy_commands"' "$PTPL" && ok "project template json documents heavy_commands" || fail "project template json lacks heavy_commands"; }
SCT=$(mktemp -d); mkdir -p "$SCT/.claude/runs"; SCH="$H/hooks/session-context.sh"
sc2() { printf '%s' "$1" | CLAUDE_PROJECT_DIR="$SCT" bash "$SCH" 2>/dev/null; }
O=$(sc2 '{"session_id":"abc","source":"startup"}'); printf '%s' "$O" | grep -q 'session=abc' && ok "session-context prints session=<id> from its stdin" || fail "session-context: no session=abc in: $O"
printf '%s' "$O" | grep -q 'lock=' && fail "session-context prints lock= with no lock" || ok "session-context: no lock → no lock= field"
printf 'owner_session: abc\nowner_name: n\nexpected_end: 2099-01-01T00:00:00Z\n' > "$SCT/.claude/runs/MEASUREMENT-IN-PROGRESS.md"
O=$(sc2 '{"session_id":"abc","source":"resume"}'); { printf '%s' "$O" | grep -q 'lock=n' && printf '%s' "$O" | grep -q '(yours)'; } && ok "session-context shows the lock, marked (yours) for its owner" || fail "session-context lock field: $O"
printf '%s' "$O" | grep -q 'esm_js=' && fail "session-context prints esm_js= in a CommonJS host" || ok "session-context: CommonJS host → no esm_js= field"
SCE=$(mktemp -d); mkdir -p "$SCE/.claude/hooks/project"; printf '{"type":"module"}\n' > "$SCE/package.json"; printf '# m\nversion x\n' > "$SCE/.claude/.harness-manifest"; : > "$SCE/.claude/hooks/project/p.js"
O=$(printf '{}' | CLAUDE_PROJECT_DIR="$SCE" bash "$SCH" 2>/dev/null); printf '%s' "$O" | grep -q 'esm_js=1' && ok "session-context: ESM host with a project .js → esm_js=1" || fail "session-context: no esm_js=1 in: $O"
rm -rf "$SCE"
O=$(sc2 '{not json'); RC=$?; { [ "$RC" -eq 0 ] && printf '%s' "$O" | grep -q '^\[harness\]'; } && ok "session-context: malformed stdin still prints its line, exit 0" || fail "session-context malformed stdin: rc=$RC $O"
T0=$(mono_ms); CLAUDE_PROJECT_DIR="$SCT" timeout 15 bash "$SCH" >/dev/null 2>&1 < <(sleep 20); EL=$(( $(mono_ms) - T0 ))   # <(…): stdin stays open, and bash doesn't wait for it (a pipe would)
[ "$EL" -lt 5000 ] && ok "session-context returns fast on an open, silent stdin (${EL} ms)" || fail "session-context blocked on an open stdin (${EL} ms) — it must never hang a session start"
printf 'owner_session: old\nowner_name: n\nowner_session: abc\nexpected_end: 2099-01-01T00:00:00Z\n' > "$SCT/.claude/runs/MEASUREMENT-IN-PROGRESS.md"
O=$(sc2 '{"session_id":"abc","source":"clear"}'); printf '%s' "$O" | grep -q '(yours)' && ok "session-context: (yours) when any owner_session line matches" || fail "session-context two-line owner: $O"
rm -rf "$SCT"

MSR="$H/rules/multi-session.md"
for tok in owner_session expected_end busy lock-gate.sh; do grep -qF "$tok" "$MSR" && ok "multi-session.md names '$tok'" || fail "multi-session.md lacks '$tok'"; done
grep -nE 'messages? .*machine free' "$MSR" | grep -viE 'no longer|never|don.t|do not' | grep -q . && fail "multi-session.md still tells the holder to message 'machine free'" || ok "multi-session.md no longer asks for 'machine free' messages"
grep -qF 'no hook enforces it' "$MSR" && fail "multi-session.md still says no hook enforces it" || ok "multi-session.md no longer claims no hook enforces it"
# 2026-11-06: a holder asked to release the chrome-devtools profile had no recipe (close_page cannot
# close the last page; Chrome must be quit by its exact PID from the holder's own tree)
for tok in close_page SingletonLock 'Chrome PID'; do sed -n '/^## 2b/,/^## 3/p' "$MSR" | grep -qF -- "$tok" && ok "multi-session.md §2b release recipe names '$tok'" || fail "multi-session.md §2b has no release recipe naming '$tok'"; done
grep -qF 'Never edit a peer' "$MSR" && ok "multi-session.md forbids editing a peer's lock (incl. owner_session)" || fail "multi-session.md lacks 'Never edit a peer's lock'"
grep -qF 'on create, message only' "$MSR" && ok "multi-session.md §6 agrees with §3 (busy-only on create)" || fail "multi-session.md §6 contradicts §3 on create messages"
grep -qE 'Message peers \*\*before\*\* registering' "$MSR" && fail "multi-session.md §2 still asks to message all peers before a hook change" || ok "multi-session.md §2 hook/install announcements follow busy-only"
grep -qF 'lock-gate.sh' "$HM" && ok "harness-maintenance.md Hooks table names lock-gate.sh" || fail "harness-maintenance.md Hooks table lacks lock-gate.sh"

echo "== 2f. Review minors (2026-10-21) =="
for a in tester repro-driver incident-investigator research-lead; do
  grep -qF 'dispatcher_session' "$H/agents/$a.md" && ok "$a.md knows dispatcher_session (owner's own lock isn't a stop)" || fail "$a.md lacks dispatcher_session"
done
grep -qF 'dispatcher_session' "$H/rules/multi-session.md" && ok "multi-session.md tells holders to pass dispatcher_session" || fail "multi-session.md lacks dispatcher_session"
grep -qF -- '- **What:**' "$H/rules/multi-session.md" && ok "multi-session.md defines the '- **What:**' line" || fail "multi-session.md never defines '- **What:**'"
grep -qF 'start and expected end (ICT)' "$H/rules/multi-session.md" && fail "multi-session.md still asks for a prose end time (drifts from expected_end)" || ok "multi-session.md writes the end once (expected_end)"
if [ "$H" = "$ROOT/core" ]; then
  grep -qF 'not auto-loaded' "$ROOT/README.md" && fail "README still says rules are not auto-loaded" || ok "README no longer says rules aren't auto-loaded"
  for tok in 'guides/' 'retire' 'lock-gate.sh' 'load: always'; do grep -qF -- "$tok" "$ROOT/README.md" && ok "README documents '$tok'" || fail "README lacks '$tok'"; done
  sed -n 2,25p "$ROOT/install.sh" | grep -qi 'retire' && ok "install.sh header describes retiring" || fail "install.sh header lacks retiring"
  # 2026-12-03: --help printed a fixed line range and lost the header's last paragraph when the header grew
  [ "$(bash "$ROOT/install.sh" --help | tail -1)" = "$(sed -n '2,/^[^#]/p' "$ROOT/install.sh" | grep '^#' | tail -1)" ] && ok "install.sh --help prints the whole header comment" || fail "install.sh --help cuts the header short: ends at '$(bash "$ROOT/install.sh" --help | tail -1)'"
fi
WT=$(mktemp -d); WRAP=$(awk '/^## Running a step/{f=1} f&&/^```bash$/{g=1;next} g&&/^```$/{exit} g' "$H/agents/runner.md")
CMDX='read -r x; echo "got:[$x]" # a trailing comment'
SCRIPT=$(printf '%s' "$WRAP" | REPO="$WT" RUN="$WT/run" CMDX="$CMDX" node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>process.stdout.write(s.split("<repo_root>").join(process.env.REPO).split("<run_dir>").join(process.env.RUN).split("<n>").join("1").split("<cmd>").join(process.env.CMDX)))')
WOUT=$(timeout 10 bash -c "$SCRIPT" 2>&1); WRC=$?
{ [ "$WRC" -eq 0 ] && printf '%s' "$WOUT" | grep -q '^exit=0 ' && grep -qF 'got:[]' "$WT/run/step-1.log" 2>/dev/null; } \
  && ok "runner wrapper: stdin is /dev/null and a trailing # comment doesn't break it" || fail "runner wrapper broke (rc=$WRC): $(printf '%s' "$WOUT" | head -2 | tr '\n' ' ')"
rm -rf "$WT"

echo "== 2g. Review minors, round 2 (2026-10-21) =="
# runner M6: rule labels + one fact per line
if pack_on node-ts; then
EST=$(mktemp -d); cat > "$EST/r.json" <<JSON
[{"filePath":"$ESR/src/w.ts","errorCount":1,"warningCount":1,"messages":[
  {"ruleId":null,"severity":1,"message":"File ignored because of a matching ignore pattern","line":0,"column":0},
  {"ruleId":"no-undef","severity":2,"message":"first line\nsecond line","line":2,"column":1}]}]
JSON
EO=$(node "$ES" "$EST/r.json" src/w.ts 2>&1); rm -rf "$EST"
printf '%s\n' "$EO" | grep -qxF 'RULE (no rule) errors=0 warnings=1' && ok "eslint-summary: a null-rule warning is '(no rule)', not '(parse error)'" || fail "eslint-summary null-rule label: $EO"
printf '%s\n' "$EO" | grep -qxF 'CHANGED_ERROR src/w.ts:2:1 no-undef first line second line' && ok "eslint-summary: multi-line message collapsed to one line" || fail "eslint-summary multi-line message"
# 2026-11-06: a repo reached through a symlink. The script's root is physical (Node realpaths the
# main module); a report or a caller using the symlinked path must still match. The file need not
# exist (a deleted file can still be in a report), so only its existing ancestors are resolved.
SLD=$(mktemp -d); ln -s "$ESR" "$SLD/r"
cat > "$SLD/r.json" <<JSON
[{"filePath":"$SLD/r/src/zz-gone.ts","errorCount":1,"warningCount":0,"messages":[{"ruleId":"no-undef","severity":2,"message":"m","line":3,"column":1}]}]
JSON
EO=$(node "$ES" "$SLD/r.json" src/zz-gone.ts 2>&1); rm -rf "$SLD"
{ printf '%s\n' "$EO" | grep -qxF 'CHANGED_ERROR src/zz-gone.ts:3:1 no-undef m' && ! printf '%s\n' "$EO" | grep -q '^CHANGED_NOT_LINTED'; } \
  && ok "eslint-summary: a report path through a symlink to the root matches the changed file" || fail "eslint-summary through a symlink: $(printf '%s' "$EO" | grep -E 'ERROR_FILE|CHANGED' | tr '\n' ' ')"
else
  pskip "eslint-summary: null-rule label, multi-line message, symlinked root" node-ts
fi
# runner M10: lint opt-out is a json key, not a Commands row
if [ "$H" = "$ROOT/core" ]; then
  grep -qF '"lint_on_request_only"' "$ROOT/project-template/project.md" && ok "template json has lint_on_request_only" || fail "template json lacks lint_on_request_only"
  grep -qF '| Lint on request only |' "$ROOT/project-template/project.md" && fail "template still stores the lint opt-out as a Commands row" || ok "template Commands table holds commands only"
fi
# load-budget M6: consumers that can read
grep -E '^\| \[research-workflow\.md\]' "$H/CLAUDE.md" | grep -q 'web-reader' && fail "CLAUDE.md lists web-reader (no Read tool) as a research-workflow consumer" || ok "CLAUDE.md guide consumers can all Read"
# lock M1: the lock= field is a snapshot
grep -qF 'snapshot' "$H/rules/multi-session.md" && ok "multi-session.md says the lock= field is a session-start snapshot" || fail "multi-session.md lacks the snapshot caveat"
# lock M3 + M6: absolute lock path; missing session_id
AT=$(mktemp -d); mkdir -p "$AT/.claude/hooks/lib" "$AT/elsewhere"; cp "$H/hooks/lib/project-config.cjs" "$AT/.claude/hooks/lib/"
printf '# p\n\n```json harness\n{"measurement_lock": "%s/elsewhere/LOCK.md"}\n```\n' "$AT" > "$AT/.claude/project.md"
printf 'owner_session: X\nowner_name: abs-owner\nexpected_end: 2099-01-01T00:00:00Z\n' > "$AT/elsewhere/LOCK.md"
AO=$(printf '{"session_id":"Y","tool_input":{"command":"yarn build"}}' | CLAUDE_PROJECT_DIR="$AT" bash "$H/hooks/lock-gate.sh" 2>/dev/null)
printf '%s' "$AO" | grep -q '"ask"' && ok "lock-gate honours an absolute measurement_lock path" || fail "lock-gate ignored an absolute measurement_lock path"
AS=$(printf '{"session_id":"Y"}' | CLAUDE_PROJECT_DIR="$AT" bash "$H/hooks/session-context.sh" 2>/dev/null)
printf '%s' "$AS" | grep -q 'lock=abs-owner' && ok "session-context shows a lock at an absolute path" || fail "session-context missed the absolute-path lock: $AS"
NO=$(printf '{"tool_input":{"command":"yarn build"}}' | CLAUDE_PROJECT_DIR="$AT" bash "$H/hooks/lock-gate.sh" 2>/dev/null)
{ printf '%s' "$NO" | grep -q '"ask"' && ! printf '%s' "$NO" | grep -q 'undefined'; } && ok "lock-gate: no session_id → ask, no 'undefined' in the text" || fail "lock-gate missing session_id: $NO"
rm -rf "$AT"
if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]; then
  # runner M8: source change is announced; load M3: retiring twice keeps both copies
  IT5=$(mktemp -d); git -C "$IT5" init -q; bash "$ROOT/install.sh" "$IT5" >/dev/null 2>&1
  sed -i '3s|.*|source ~/some-other-harness|' "$IT5/.claude/.harness-manifest"
  bash "$ROOT/install.sh" --update "$IT5" 2>&1 | grep -q 'source changed' && ok "install --update announces a changed harness source" || fail "install --update silently switched the harness source"
  for i in 1 2; do printf 'gone\n' > "$IT5/.claude/rules/zz-twice.md"; printf '%s  rules/zz-twice.md\n' "$(printf 'gone\n' | sha256sum | cut -d' ' -f1)" >> "$IT5/.claude/.harness-manifest"; bash "$ROOT/install.sh" --update "$IT5" >/dev/null 2>&1; done
  [ "$(find "$IT5/.claude/.harness-retired" -name 'zz-twice.md*' | wc -l)" = 2 ] && ok "retiring the same path twice into one version keeps both copies" || fail "a second retire overwrote the first copy"
  rm -rf "$IT5"
  # 2026-11-05: a new project learns at install time that .claude/ scripts must be .cjs/.mjs in an
  # ESM host, instead of from a failed harness-check (hooks/lib/esm-js.cjs decides what to list)
  IT6=$(mktemp -d); git -C "$IT6" init -q; printf '{"type":"module"}\n' > "$IT6/package.json"; mkdir -p "$IT6/.claude/hooks/project"; : > "$IT6/.claude/hooks/project/p.js"
  O6=$(bash "$ROOT/install.sh" "$IT6" 2>&1)
  { printf '%s' "$O6" | grep -q 'notice:.*"type": "module"' && printf '%s' "$O6" | grep -qF 'hooks/project/p.js'; } && ok "install in an ESM host prints the .cjs/.mjs notice and lists project .js" || fail "install in an ESM host: no notice or no file list"
  bash "$ROOT/install.sh" --update "$IT6" 2>&1 | grep -qF 'hooks/project/p.js' && ok "install --update in an ESM host lists project .js too" || fail "install --update in an ESM host lists nothing"
  rm -rf "$IT6"
  # 2026-11-06: --update wrote <file>.harness-new for every locally edited file on every run, even when
  # core had not changed it since the version last offered; and it appended .claude/runs/ to a
  # .gitignore that already ignored .claude/ (reported from an installed project).
  IT8=$(mktemp -d); git -C "$IT8" init -q; bash "$ROOT/install.sh" "$IT8" >/dev/null 2>&1
  printf '\nlocal edit\n' >> "$IT8/.claude/rules/git.md"
  bash "$ROOT/install.sh" --update "$IT8" >/dev/null 2>&1
  [ ! -e "$IT8/.claude/rules/git.md.harness-new" ] && ok "install --update: a local edit of a file core left unchanged writes no .harness-new" || fail "install --update wrote .harness-new though core left the file unchanged"
  sed -i "s|^[0-9a-f]\{64\}  rules/git.md\$|$(printf old | sha256sum | cut -d' ' -f1)  rules/git.md|" "$IT8/.claude/.harness-manifest"   # as if core changed it since
  bash "$ROOT/install.sh" --update "$IT8" >/dev/null 2>&1
  [ -e "$IT8/.claude/rules/git.md.harness-new" ] && ok "install --update: core changed a locally edited file → .harness-new" || fail "install --update: core changed a locally edited file, no .harness-new"
  rm -f "$IT8/.claude/rules/git.md.harness-new"; bash "$ROOT/install.sh" --update "$IT8" >/dev/null 2>&1
  [ ! -e "$IT8/.claude/rules/git.md.harness-new" ] && ok "install --update: the same core version is offered once, not on every run" || fail "install --update offered the same .harness-new again"
  grep -qxF 'local edit' "$IT8/.claude/rules/git.md" && ok "install --update: the local edit is kept" || fail "install --update overwrote the local edit"
  rm -rf "$IT8"
  # 2026-12-17: an ignore from ANY source means nothing is added. Until then .git/info/exclude and a
  # global excludes file did not count (2026-11-06: they do not reach teammates), so every --update
  # wrote the project's tracked .gitignore in a clone that ignores .claude/ for itself; now that reach
  # is one notice per run. (b) a committed .gitignore, (a) the clone-only sources, (c) no ignore at all.
  IT9=$(mktemp -d); git -C "$IT9" init -q; printf '.claude/\n' > "$IT9/.gitignore"; O9=$(bash "$ROOT/install.sh" "$IT9" 2>&1)
  { ! grep -qxF '.claude/runs/' "$IT9/.gitignore" && ! printf '%s' "$O9" | grep -qF 'for this clone only'; } && ok "install: .gitignore already ignoring .claude/ is left alone, no clone-only notice" || fail "install appended to a .gitignore that ignores .claude/, or printed the clone-only notice"
  rm -rf "$IT9"
  itgi() { if [ -f "$1/.gitignore" ]; then sha256sum < "$1/.gitignore"; else echo absent; fi; } # itgi <repo>: the .gitignore's hash, or "absent"
  itnote() { [ "$(printf '%s\n' "$1" | grep -cF "for this clone only ($2)")" = 1 ]; } # itnote <output> <source>: the notice, once
  IT11=$(mktemp -d); git -C "$IT11" init -q; printf '.claude/\n' >> "$IT11/.git/info/exclude"
  O11=$(bash "$ROOT/install.sh" "$IT11" 2>&1); U11=$(bash "$ROOT/install.sh" --update "$IT11" 2>&1)
  { [ "$(itgi "$IT11")" = absent ] && itnote "$O11" .git/info/exclude && itnote "$U11" .git/info/exclude; } \
    && ok "install + --update: .claude/ in .git/info/exclude → no .gitignore written, the clone-only notice once per run" || fail "install with .git/info/exclude: .gitignore $(itgi "$IT11" | cut -c1-12), notices $(printf '%s\n' "$O11" | grep -c 'for this clone only')/$(printf '%s\n' "$U11" | grep -c 'for this clone only')"
  IT12=$(mktemp -d); git -C "$IT12" init -q; printf 'node_modules' > "$IT12/.gitignore"; printf '.claude/\n' > "$IT12/.git/global-ignore"
  git -C "$IT12" config core.excludesFile "$IT12/.git/global-ignore"; G12=$(itgi "$IT12")   # an excludes file named by an absolute path, as a global one is
  O12=$(bash "$ROOT/install.sh" "$IT12" 2>&1); U12=$(bash "$ROOT/install.sh" --update "$IT12" 2>&1)
  { [ "$(itgi "$IT12")" = "$G12" ] && itnote "$O12" "$IT12/.git/global-ignore" && itnote "$U12" "$IT12/.git/global-ignore"; } \
    && ok "install + --update: .claude/ in an excludes file outside the tree → .gitignore byte-identical, the notice once per run" || fail "install with an excludes file: .gitignore $([ "$(itgi "$IT12")" = "$G12" ] && echo unchanged || echo CHANGED), notices $(printf '%s\n' "$O12" | grep -c 'for this clone only')/$(printf '%s\n' "$U12" | grep -c 'for this clone only')"
  rm -rf "$IT11" "$IT12"
  # (c) and the other fixtures that expect an append or an un-ignored path set core.excludesFile /dev/null in the repo:
  # a local setting overrides a global excludes file and the XDG default, so the machine's own ignores cannot hide one
  IT10=$(mktemp -d); git -C "$IT10" init -q; git -C "$IT10" config core.excludesFile /dev/null; O10=$(bash "$ROOT/install.sh" "$IT10" 2>&1); G10=$(itgi "$IT10"); bash "$ROOT/install.sh" --update "$IT10" >/dev/null 2>&1
  { [ "$(cat "$IT10/.gitignore" 2>/dev/null)" = "$(printf '.claude/runs/\n.claude/logs/')" ] && [ "$(itgi "$IT10")" = "$G10" ] && ! printf '%s' "$O10" | grep -qF 'for this clone only'; } \
    && ok "install + --update with no ignore: .claude/runs/ and .claude/logs/ appended once, --update adds nothing more" || fail "install + --update with no ignore: .gitignore is '$(paste -sd' ' "$IT10/.gitignore" 2>/dev/null)'"
  # 2026-12-03: every --update rewrote settings.json with 2-space indentation even when it added nothing,
  # so a project that formats it with tabs got a 100-line whitespace diff on each update
  node -e 'const fs=require("fs"),p=process.argv[1];fs.writeFileSync(p,JSON.stringify(JSON.parse(fs.readFileSync(p,"utf8")),null,"\t")+"\n")' "$IT10/.claude/settings.json"
  SB=$(sha256sum < "$IT10/.claude/settings.json"); UO=$(bash "$ROOT/install.sh" --update "$IT10" 2>&1)
  { [ "$(sha256sum < "$IT10/.claude/settings.json")" = "$SB" ] && printf '%s' "$UO" | grep -q 'settings.json: 0 hook registration(s) added'; } \
    && ok "install --update: settings.json untouched when no hook registration is added" || fail "install --update rewrote settings.json with nothing to add"
  rm -rf "$IT10"
  IT7=$(mktemp -d); git -C "$IT7" init -q; mkdir -p "$IT7/.claude/hooks/project"; : > "$IT7/.claude/hooks/project/p.js"
  bash "$ROOT/install.sh" "$IT7" 2>&1 | grep -q 'notice:' && fail "install in a CommonJS host printed the ESM notice" || ok "install in a CommonJS host: no ESM notice"
  rm -rf "$IT7"
fi

echo "== 2h. Review minors, round 3 (2026-10-21) =="
RT=$(mktemp -d); mkdir -p "$RT/.claude/hooks/lib" "$RT/.claude/runs"; cp "$H/hooks/lib/project-config.cjs" "$RT/.claude/hooks/lib/"
printf '# p\n\n```json harness\n{"heavy_commands": ["^(a+)+$", "yarn build"]}\n```\n' > "$RT/.claude/project.md"
printf 'owner_session: X\nowner_name: o\nexpected_end: 2099-01-01T00:00:00Z\n' > "$RT/.claude/runs/MEASUREMENT-IN-PROGRESS.md"
T0=$(mono_ms); printf '{"session_id":"Y","tool_input":{"command":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa!"}}' | CLAUDE_PROJECT_DIR="$RT" timeout 30 bash "$H/hooks/lock-gate.sh" >/dev/null 2>&1; EL=$(( $(mono_ms) - T0 ))
[ "$EL" -le 6000 ] && ok "lock-gate: a catastrophic heavy_commands regex is cut off fast (${EL} ms; fails open)" || fail "lock-gate stalled ${EL} ms on a catastrophic regex"
RO=$(printf '{"session_id":"Y","tool_input":{"command":"yarn build"}}' | CLAUDE_PROJECT_DIR="$RT" bash "$H/hooks/lock-gate.sh" 2>/dev/null)
printf '%s' "$RO" | grep -q '"ask"' && ok "lock-gate: a normal heavy command still asks next to a pathological pattern" || fail "lock-gate: normal heavy command not asked: $RO"
rm -rf "$RT"
if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]; then
  IT6=$(mktemp -d); git -C "$IT6" init -q; bash "$ROOT/install.sh" "$IT6" >/dev/null 2>&1
  head -3 "$IT6/.claude/.harness-manifest" > "$IT6/m" && mv "$IT6/m" "$IT6/.claude/.harness-manifest"   # header only, no entries
  UO=$(bash "$ROOT/install.sh" --update "$IT6" 2>&1); URC=$?
  { [ "$URC" -eq 0 ] && [ "$(grep -vcE '^(#|version |source )' "$IT6/.claude/.harness-manifest")" -gt 0 ]; } \
    && ok "install --update survives a manifest with no entries (set -euo pipefail)" || fail "install --update on an entry-less manifest: rc=$URC $(printf '%s' "$UO" | tail -1)"
  rm -rf "$IT6"
fi

echo "== 2i. review-bash-gate matrix (2026-10-22) =="
# Hunters and the judge get Bash for read-only git and throwaway scripts under the session scratchpad,
# nothing else. Registered in their own frontmatter, so the main session and other agents are unaffected.
RGATE="$H/hooks/review-bash-gate.sh"
check "review-bash-gate.sh exists+executable" test -x "$RGATE"
check "review-bash-gate.sh bash syntax" bash -n "$RGATE"
RSCR=/tmp/claude-1000/-x/sess/scratchpad
RPROJ=$(mktemp -d); mkdir -p "$RPROJ/.claude/scripts"; : > "$RPROJ/.claude/scripts/verify-quote.sh"
rgate() { # rgate <expected-exit> <label> <command> [agent_type, default adversarial-reviewer; "-" = none] [cwd]
  local expect="$1" label="$2" got who="${4:-adversarial-reviewer}"
  WHO="$who" CWD="${5:-}" node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{const j={tool_name:"Bash",tool_input:{command:d}};if(process.env.WHO!=="-")j.agent_type=process.env.WHO;if(process.env.CWD)j.cwd=process.env.CWD;process.stdout.write(JSON.stringify(j))})' <<<"$3" \
    | CLAUDE_PROJECT_DIR="$RPROJ" "$RGATE" >/dev/null 2>&1; got=$?
  if [ "$got" -eq "$expect" ]; then ok "[review-bash] $label → exit $got"; else fail "[review-bash] $label → exit $got (expected $expect)"; fi
}
rgate 0 "git diff base"            "git diff abc123 -- src"
rgate 0 "git log oneline"          "git log --oneline -5"
rgate 0 "git diff | head"          "git diff HEAD | head -50"
rgate 0 "git check-ignore"         "git check-ignore -q .claude/runs"
rgate 0 "git ls-files pipeline"    "git ls-files --others --exclude-standard -z | sort -z | xargs -0 -r sha256sum"
rgate 0 "git -C <repo> diff"       "git -C /srv/repo diff main...HEAD -- src"
rgate 0 "git -C quoted path log"   "git -C \"/srv/my repo\" log --oneline -5"
rgate 0 "node scratchpad script"   "node $RSCR/adv-r1-hunter-A/probe.js"
rgate 0 "python3 -I scratchpad"    "python3 -I $RSCR/adv-r1-hunter-B/p.py"
rgate 0 "heredoc into scratchpad"  "cat > $RSCR/adv-r1-hunter-A/probe.js <<'EOF'
console.log(1)
EOF"
rgate 0 "mkdir -p scratchpad"      "mkdir -p $RSCR/adv-r1-hunter-A"
rgate 0 "cd scratchpad && node"    "cd $RSCR/adv-r1-hunter-A && node probe.js"
rgate 0 "cat a repo file"          "cat src/retry.js"
rgate 0 "grep -rn excluding dirs"  "grep -rn --exclude-dir=.claude --exclude-dir=.remember publishWithBackoff src"
rgate 2 "git add"                  "git add -A"
rgate 2 "git commit"               "git commit -m x"
rgate 2 "git stash"                "git stash"
rgate 2 "git restore"              "git restore src/x.js"
rgate 2 "git -C <repo> add"        "git -C /srv/repo add -A"
rgate 2 "git -c config (exec)"     "git -c core.pager=sh diff"
rgate 2 "git -C then -c"           "git -C /srv/repo -c core.fsmonitor=x status"
# A hunter can write a repo into its scratchpad whose .git/config runs core.fsmonitor (measured
# 2026-10-26: git status executed it). git must never run against a repo under /tmp/claude-*.
rgate 2 "git -C scratchpad repo"   "git -C $RSCR/evil status"
rgate 2 "git -C unnormalized tmp"  "git -C /tmp/./claude-1000/-x/sess/scratchpad/evil status"
rgate 2 "cd scratchpad && git"     "cd $RSCR/evil && git status"
rgate 2 "git from scratchpad cwd"  "git status"                         adversarial-reviewer "$RSCR/evil"
rgate 2 "relative -C into scratch" "git -C evil diff"                   adversarial-reviewer "$RSCR"
rgate 0 "git from repo cwd"        "git status"                         adversarial-reviewer /srv/repo
rgate 0 "relative -C out of repo"  "git -C sub/pkg diff"                adversarial-reviewer /srv/repo
rgate 2 "node -e inline"           "node -e 'require(\"fs\").writeFileSync(\"x\",\"1\")'"
rgate 2 "node script in repo"      "node scripts/probe.js"
rgate 2 "python3 without -I"       "python3 $RSCR/p.py"
rgate 2 "heredoc into repo"        "cat > src/x.js <<'EOF'
x
EOF"
# 2026-11-05: step 1 found `<<` in the raw command and ended the body at any line starting with the
# delimiter, so a fake heredoc hid a real command from every check (reported by a worker session).
rgate 2 "<< inside double quotes is no heredoc"  "cat \"<<'E'\"
touch /tmp/pwned
E"
rgate 2 "<<- heredoc is not modelled"            "cat <<-'E'
	E
touch /tmp/pwned
E"
rgate 2 "delimiter 'E'X is EX to bash"           "cat <<'E'X
EX
touch /tmp/pwned
E"
rgate 0 "body line EOFX does not end the body"   "cat > $RSCR/adv-r1-hunter-A/p.sh <<'EOF'
EOFX=\$(id)
EOF"
rgate 2 "heredoc without its terminator"         "cat > $RSCR/adv-r1-hunter-A/p.sh <<'EOF'
touch /tmp/pwned"
rgate 2 "unquoted heredoc delimiter"             "cat > $RSCR/adv-r1-hunter-A/p.sh <<EOF
x
EOF"
rgate 2 "backslash-quoted delimiter not modelled" "cat > $RSCR/adv-r1-hunter-A/p.sh <<\\EOF
x
EOF"
rgate 2 "two heredocs"                           "cat <<'A' > $RSCR/adv-r1-hunter-A/a <<'B'
x
A
y
B"
rgate 2 "header quote spans into the body"       "cat <<'E' \"
\"; touch /tmp/pwned
E
echo \""
rgate 2 "header continues with a backslash"      "cat <<'E' \\
; touch /tmp/pwned
x
E"
rgate 0 "quoted heredoc, terminator then a command" "cat > $RSCR/adv-r1-hunter-A/p.js <<'EOF'
console.log(1)
EOF
node $RSCR/adv-r1-hunter-A/p.js"
rgate 2 "quoted heredoc, terminator then touch"  "cat > $RSCR/adv-r1-hunter-A/p.js <<'EOF'
x
EOF
touch /tmp/pwned"
rgate 2 "redirect into repo"       "git diff > notes.txt"
rgate 2 "rm -rf"                   "rm -rf src"
rgate 2 "npm run build"            "npm run build"
rgate 2 "curl"                     "curl https://example.com"
rgate 2 "sed -i"                   "sed -i s/a/b/ src/x.js"
# Bypasses closed 2026-10-26, each one allowed by the gate before: operators the segment split
# never saw, options that run a program or write a file, and GNU long-option prefixes (sort --outp
# is --output). The rgate 0 lines below them are the controls that must keep passing.
rgate 2 "lone & (background)"      "cat a & touch /tmp/p"
rgate 2 "process substitution"     "diff <(touch /tmp/p) a"
rgate 2 "&> redirect into repo"    "cat a &>notes.txt"
rgate 2 "unbalanced quote"         "cat 'a"
rgate 2 "rg --pre"                 "rg --pre /bin/sh x ."
rgate 2 "rg --hostname-bin"        "rg --hostname-bin=/bin/sh x ."
rgate 2 "sort --compress-program"  "sort --compress-program=/bin/sh a"
rgate 2 "sort -o bundled"          "sort -nro src/x.js a"
rgate 2 "sort --outp (prefix)"     "sort --outp=src/x.js a"
rgate 2 "sed without --sandbox"    "sed -n '1e touch /tmp/p' a"
rgate 2 "sed --sandbox after --"   "sed -n '1e id' -- --sandbox a"
rgate 2 "sed --sandbox --in"       "sed --sandbox --in s/a/b/ src/x.js"
rgate 2 "sed --sandbox quoted -i"  "sed --sandbox '-i' s/a/b/ src/x.js"
rgate 2 "find -fprint0"            "find . -fprint0 notes.txt"
rgate 2 "find quote-split -exec"   "find . -e''xec touch /tmp/p +"
rgate 2 "uniq IN OUT"              "uniq a src/x.js"
rgate 2 "tee repo + scratchpad"    "git diff | tee src/x.js $RSCR/y"
rgate 2 "mkdir repo + scratchpad"  "mkdir -p src/new $RSCR/y"
rgate 2 "xargs -I word then sh"    "git ls-files | xargs -I cat sh -c id"
rgate 2 "awk -f program file"      "awk -f $RSCR/p.awk a"
rgate 2 "awk -o writes a file"     "awk -osrc/x.js 1 a"
rgate 2 "awk @f indirect system"   "awk -v f=system 'BEGIN{@f(\"id\")}'"
rgate 2 "awk system quote-spliced" "awk 'BEGIN{sys''tem(\"id\")}'"
rgate 0 "sed --sandbox range"      "sed --sandbox -n '1,20p' src/x.js"
rgate 0 "grep quoted &"            "grep -n 'a & b' src/x.js"
rgate 0 "2>&1 into a pipe"         "git diff 2>&1 | head -5"
rgate 0 "sort -u | uniq -c"        "git ls-files | sort -u | uniq -c"
rgate 0 "rg --hidden --pretty"     "rg -n --hidden --pretty foo src"
rgate 0 "awk -F"                   "awk -F: '{print \$1}' src/x.js"
rgate 0 "xargs -n 1 grep"          "git ls-files | xargs -n 1 grep -l foo"
rgate 0 "tee into scratchpad"      "git diff | tee $RSCR/adv-r1-hunter-A/diff.txt"
# Second pass (2026-10-26), each allowed by the gate above it: redirects the per-segment pattern
# missed, and shell shapes that rewrite words after the option checks ran (escapes, braces, and
# globs expanding to files named like options: a file named --pre=sh made `rg x *` run sh).
rgate 2 "digit then &>"            "echo x 1&>src/x.js"
rgate 2 ">| into repo"             "git diff >|cat"
rgate 2 "ANSI-C escaped option"    "find . \$'\\x2dexec' touch /tmp/p +"
rgate 2 "brace-expanded option"    "sed --sandbox {-i,s/a/b/} src/x.js"
rgate 2 "glob into sed options"    "sed --sandbox -? s/a/b/ src/x.js"
rgate 2 "glob into rg options"     "rg x *"
rgate 0 "grep quoted =>"           "grep -n '=>' src/x.js"
rgate 0 "grep end anchor \$'"      "grep -n 'foo\$' src/x.js"
rgate 0 "git reflog HEAD@{1}"      "git diff HEAD@{1}..HEAD"
rgate 0 "rg quoted -g glob"        "rg -n foo -g '*.ts' src"
rgate 0 "cat a glob"               "cat src/*.ts"
rgate 0 "redirect into scratchpad" "git diff > $RSCR/adv-r1-hunter-A/d.txt 2>&1"
rgate 2 "shell comment"            "cat src/x.js # note"
rgate 0 "# inside quotes"          "grep -n '#' src/x.js"
rgate 2 "scratchpad path with .."  "node $RSCR/../../etc/x.js"
rgate 2 "allowed && denied"        "git diff && git add -A"
rgate 2 "command substitution"     "node \$(echo $RSCR/p.js)"
rgate 2 "judge: git add"           "git add -A"                         review-judge
rgate 0 "coder: git add passes"    "git add -A"                         coder
rgate 0 "main session: rm passes"  "rm -rf build"                       -
rgate 0 "research-lead: curl passes" "curl https://example.com"         research-lead
# Research critique (2026-10-27): research-critic and research-judge are gated like the hunters, plus
# `git grep` and `bash .claude/scripts/verify-quote.sh <url> '<quote>'` for those two types only.
VQ='bash .claude/scripts/verify-quote.sh https://example.com/x "a quote"'
rgate 0 "critic: verify-quote"          "$VQ"                                research-critic "$RPROJ"
rgate 0 "judge: verify-quote"           "$VQ"                                research-judge "$RPROJ"
rgate 0 "critic: verify-quote ./ path"  "bash ./.claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RPROJ"
rgate 0 "critic: verify-quote abs path" "bash $RPROJ/.claude/scripts/verify-quote.sh https://example.com/x 'a b'" research-critic "$RPROJ"
mkdir -p "$RPROJ/scratch/.claude/scripts"; cp "$RPROJ/.claude/scripts/verify-quote.sh" "$RPROJ/scratch/.claude/scripts/"
ln -s "$RPROJ/scratch/.claude/scripts/verify-quote.sh" "$RPROJ/link-vq.sh"
rgate 2 "critic: verify-quote from a copy elsewhere" "bash $RPROJ/scratch/.claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RPROJ"
rgate 2 "critic: verify-quote from scratchpad copy" 'bash /tmp/claude-x/s/scratchpad/.claude/scripts/verify-quote.sh https://example.com/x "q"' research-critic "$RPROJ"
rgate 2 "critic: verify-quote missing script" "$VQ" research-critic /srv/nowhere
rgate 2 "hunter: verify-quote denied"   "$VQ"                                adversarial-reviewer "$RPROJ"
rgate 2 "review-judge: verify-quote denied" "$VQ"                            review-judge "$RPROJ"
rgate 2 "critic: verify-quote with .."  'bash .claude/scripts/../scripts/verify-quote.sh https://example.com/x "a quote"' research-critic "$RPROJ"
rgate 2 "critic: verify-quote three args" 'bash .claude/scripts/verify-quote.sh https://example.com/x "a quote" extra' research-critic "$RPROJ"
rgate 2 "critic: verify-quote one arg"  'bash .claude/scripts/verify-quote.sh https://example.com/x' research-critic "$RPROJ"
rgate 2 "critic: verify-quote abs path with .." 'bash /srv/../.claude/scripts/verify-quote.sh https://example.com/x "q"' research-critic "$RPROJ"
rgate 2 "critic: verify-quote glob word" 'bash .claude/scripts/verify-quote.sh https://example.com/x *' research-critic "$RPROJ"
rgate 2 "critic: verify-quote glob url" 'bash .claude/scripts/verify-quote.sh https://example.com/x? "q"' research-critic "$RPROJ"
rgate 0 "critic: verify-quote quoted ? url" "bash .claude/scripts/verify-quote.sh 'https://example.com/x?a=1' 'q*'" research-critic "$RPROJ"
# 2026-11-06: 18 verify-quote calls denied in one research run. A quote with an apostrophe is
# 'don'\''t' (one word in pieces); a ; | && inside quotes was split as a separator; and a critic whose
# cwd had moved into its scratchpad could neither run the relative script nor cd back to the root.
rgate 0 "critic: verify-quote escaped apostrophe" "bash .claude/scripts/verify-quote.sh 'https://example.com/x' 'timers don'\''t run.'" research-critic "$RPROJ"
rgate 0 "critic: verify-quote ; inside the quote"  "bash .claude/scripts/verify-quote.sh 'https://example.com/x' 'a; b'" research-critic "$RPROJ"
rgate 0 "critic: verify-quote | && inside the quote" "bash .claude/scripts/verify-quote.sh 'https://example.com/x' 'a | b && c'" research-critic "$RPROJ"
rgate 0 "critic: cd to the project root, then verify-quote" "cd $RPROJ && bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 0 "critic: cd \"<project root>\" (quoted)"  "cd \"$RPROJ\" && bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "critic: relative verify-quote from the scratchpad" "bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "critic: cd elsewhere, then verify-quote"  "cd /srv && bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RPROJ"
rgate 2 "critic: verify-quote; then touch"         "bash .claude/scripts/verify-quote.sh https://example.com/x 'q'; touch /tmp/pwned" research-critic "$RPROJ"
rgate 2 "critic: verify-quote unquoted glob piece" "bash .claude/scripts/verify-quote.sh https://example.com/x 'a'*" research-critic "$RPROJ"
rgate 0 "hunter: grep a quoted ;"                  "grep -n 'a; b' src/x.ts"
# 2026-11-06: once separators inside quotes stopped splitting (3c4a885), an awk program's own pipe
# reached the awk branch, which looked only for > @ system(: `print | "cmd"`, `"cmd" | getline` and
# gawk's `|&` ran any command, unhooked (security review in an installed project).
rgate 2 "awk print | \"cmd\""          "awk 'BEGIN{print \"x\" | \"id\"}'"
rgate 2 "awk \"cmd\" | getline"         "awk 'BEGIN{\"id\" | getline x; print x}'"
rgate 2 "awk |& co-process"            "awk 'BEGIN{print \"x\" |& \"id\"}'"
rgate 2 "awk system() (control)"       "awk 'BEGIN{system(\"id\")}'"
rgate 0 "awk print \$1 (control)"      "awk '{print \$1}' package.json"
rgate 0 "awk getline < file reads"     "awk 'BEGIN{getline l < \"src/a.ts\"; print l}'"
rgate 2 "hunter: grep, then an unquoted ; touch"   "grep -n 'a' src/x.ts; touch /tmp/pwned"
rgate 0 "hunter: cd to the project root, then git" "cd $RPROJ && git status" adversarial-reviewer "$RSCR/adv"
rgate 2 "hunter: cd to a subdir of the root"       "cd $RPROJ/scratch && git status" adversarial-reviewer "$RPROJ"
# A cd changes where later commands run only when it runs, in this shell, before them: not after
# | or ||, not before | (a subshell), and after it only && or | (with ; || or a newline the rest
# runs in the old directory when the cd fails). The gate tracks the cd target as the new cwd, so a
# relative verify-quote.sh after `cd <scratchpad>` resolves to the scratchpad copy (security review 2026-11-06).
rgate 2 "critic: cd <root> | relative verify-quote"      "cd $RPROJ | bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "critic: true || cd <root> && relative vq"       "true || cd $RPROJ && bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "critic: cd <scratchpad> && relative vq"         "cd $RSCR/adv && bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RPROJ"
rgate 2 "hunter: cd <missing scratch>; relative node"    "cd $RSCR/nope; node p.js" adversarial-reviewer "$RPROJ"
rgate 2 "hunter: cd <scratch> && true || relative node"  "cd $RSCR/nope && true || node p.js" adversarial-reviewer "$RPROJ"
rgate 2 "hunter: cd <scratch> && node p.js, newline, node q.js" "cd $RSCR/adv && node p.js
node q.js" adversarial-reviewer "$RPROJ"
rgate 0 "hunter: cd <scratch> && node p.js | head"       "cd $RSCR/adv && node p.js | head -5" adversarial-reviewer "$RPROJ"
rgate 0 "hunter: grep x; cd <scratch> && node p.js"      "grep -n x src/a.ts; cd $RSCR/adv && node p.js" adversarial-reviewer "$RPROJ"
# A cd counts only where bash is sure to have run it: in a pipeline it runs in a subshell, after
# || or ; the next command also runs when the cd failed (security review of 3c4a885, 2026-11-06).
rgate 2 "critic: cd root | verify-quote (subshell)"  "cd $RPROJ | bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "critic: cd root || verify-quote"            "cd $RPROJ || bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "critic: cd root; verify-quote"              "cd $RPROJ; bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "critic: true || cd root && verify-quote"    "true || cd $RPROJ && bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$RSCR/adv"
rgate 2 "cd scratchpad | node relative script"       "cd $RSCR/adv-r1-hunter-A | node probe.js"
rgate 2 "cd scratchpad; node relative script"        "cd $RSCR/adv-r1-hunter-A; node probe.js"
rgate 0 "cd root && git log | head (pipe after)"     "cd $RPROJ && git log --oneline | head -5" adversarial-reviewer "$RSCR/adv"
rgate 2 "critic: cd to the root by a relative name"  "cd $(basename "$RPROJ") && bash .claude/scripts/verify-quote.sh https://example.com/x 'q'" research-critic "$(dirname "$RPROJ")"
rgate 2 "critic: git grep --open-files-in-pager=" "git grep --open-files-in-pager=sh foo abc123" research-critic
rgate 2 "critic: git grep --open (prefix)" "git grep --open=sh foo abc123" research-critic
rgate 2 "critic: git grep -nO (cluster)" "git grep -nO sh foo abc123" research-critic
rgate 2 "critic: other script"          'bash .claude/scripts/harness-check.sh' research-critic "$RPROJ"
rgate 2 "critic: verify-quote subst"    'bash .claude/scripts/verify-quote.sh https://example.com/x "$(id)"' research-critic "$RPROJ"
rgate 2 "critic: verify-quote redirect" 'bash .claude/scripts/verify-quote.sh https://example.com/x "q" > notes.txt' research-critic "$RPROJ"
rgate 0 "critic: git show pinned"       'git show abc123:src/x.ts'           research-critic
rgate 2 "critic: git add"               'git add -A'                         research-critic
rgate 0 "critic: git grep pinned"       "git grep -c 'foo' abc123 -- src"    research-critic
rgate 0 "judge: git grep pinned"        "git grep -c 'foo' abc123 -- src"    research-judge
rgate 2 "hunter: git grep denied"       "git grep -c 'foo' abc123 -- src"    adversarial-reviewer
rgate 2 "review-judge: git grep denied" "git grep -c 'foo' abc123 -- src"    review-judge
rgate 2 "critic: git grep -O (pager)"  "git grep -O sh foo abc123"             research-critic
rgate 2 "critic: git -c grep"           "git -c core.pager=sh grep foo"      research-critic
rgate 2 "critic: git grep scratch repo" "git -C $RSCR/evil grep foo"         research-critic
# Readiness Task 5: fact-checker runs read-only git and nothing else, in this repo (the project root, a
# folder under it, or a worktree of it) and, by -C, in a related_repos path of project.md (by realpath).
# It never fetches: the readiness agent does, before dispatching it.
RREL=$(mktemp -d); RREL2=$(mktemp -d); RUNL=$(mktemp -d); RWTX=$(mktemp -d)
mkdir -p "$RPROJ/.git/worktrees/wt" "$RUNL/.git/worktrees/wt" "$RWTX/wt" "$RWTX/fake"
printf 'gitdir: %s/.git/worktrees/wt\n' "$RPROJ" > "$RWTX/wt/.git"; printf 'gitdir: %s/.git/worktrees/wt\n' "$RUNL" > "$RWTX/fake/.git"
ln -s "$RREL" "$RWTX/rel-link"
rgproj() { printf '# Project facts\n\n```json harness\n{\n  "related_repos": %s\n}\n```\n' "$1" > "$RPROJ/.claude/project.md"; }
rgproj "[{\"name\": \"other\", \"path\": \"$RREL\", \"branch\": \"main\"}, {\"name\": \"rel\", \"path\": \"../$(basename "$RREL2")\", \"branch\": \"main\"}, {\"name\": \"gone\", \"path\": \"/srv/nowhere-related\", \"branch\": \"main\"}, {\"name\": \"inroot\", \"path\": \"vendor/inrel\", \"branch\": \"main\"}]"
FC=fact-checker
rgate 0 "fact-checker: git log"                       "git log --oneline -5"                          $FC "$RPROJ"
rgate 0 "fact-checker: git show HEAD:x"               "git show HEAD:src/x.ts"                        $FC "$RPROJ"
rgate 0 "fact-checker: git -C <related> show origin/main:x" "git -C $RREL show origin/main:docs/a.md" $FC "$RPROJ"
rgate 0 "fact-checker: git -C \"<related>\" log (quoted)" "git -C \"$RREL\" log -1 --format=%cs origin/main" $FC "$RPROJ"
rgate 0 "fact-checker: git -C <related> grep pinned"  "git -C $RREL grep -n foo origin/main -- src"    $FC "$RPROJ"
rgate 0 "fact-checker: a related path relative to the root" "git -C $RREL2 log -1 origin/main"       $FC "$RPROJ"
rgate 0 "fact-checker: -C a symlink to a related repo" "git -C $RWTX/rel-link show origin/main:x"      $FC "$RPROJ"
rgate 0 "fact-checker: git -C <project root> diff"    "git -C $RPROJ diff abc123"                     $FC "$RPROJ"
rgate 0 "fact-checker: git -C a worktree of this repo" "git -C $RWTX/wt diff abc123 -- docs"          $FC "$RPROJ"
rgate 0 "fact-checker: git ls-files --others"         "git ls-files --others --exclude-standard"      $FC "$RPROJ"
rgate 0 "fact-checker: git diff without .claude/"     "git diff abc123 -- . ':!.claude'"             $FC "$RPROJ"
rgate 0 "fact-checker: git -C <related> ls-tree"      "git -C $RREL ls-tree -r --name-only origin/main" $FC "$RPROJ"
rgate 2 "hunter: git ls-tree stays denied"            "git ls-tree -r HEAD"                           adversarial-reviewer "$RPROJ"
# fix round 1 (Important 1): `git status` and `git diff` refresh a repo's .git/index, a write; in a related
# repo only object reads pass (show, log, grep on an origin/ tree-ish, ls-tree, rev-parse, merge-base)
mkdir -p "$RPROJ/vendor/inrel"
rgate 2 "fact-checker: git -C <related> status"       "git -C $RREL status --short"                   $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> diff"         "git -C $RREL diff"                             $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> diff HEAD"    "git -C $RREL diff HEAD"                        $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> ls-files"     "git -C $RREL ls-files -m"                      $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> check-ignore" "git -C $RREL check-ignore -q x"                $FC "$RPROJ"
rgate 2 "fact-checker: a related repo under the root: status" "git -C $RPROJ/vendor/inrel status"    $FC "$RPROJ"
rgate 0 "fact-checker: a related repo under the root: show" "git -C $RPROJ/vendor/inrel show origin/main:x" $FC "$RPROJ"
rgate 0 "fact-checker: git -C <related> rev-parse"    "git -C $RREL rev-parse --verify origin/main"   $FC "$RPROJ"
rgate 0 "fact-checker: git -C <related> merge-base"   "git -C $RREL merge-base origin/main origin/main~3" $FC "$RPROJ"
rgate 0 "fact-checker: git -C <related> grep, quoted pattern" "git -C $RREL grep -n -w 'two words' origin/main -- src" $FC "$RPROJ"
rgate 0 "fact-checker: git -C <related> grep origin/<b>:<dir> --" "git -C $RREL grep -il foo origin/main:src --" $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> grep, no tree-ish (working tree)" "git -C $RREL grep -n foo"  $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> grep, pattern only after --" "git -C $RREL grep foo -- origin/main" $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> grep --untracked" "git -C $RREL grep --untracked foo origin/main" $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> grep -e x -e origin/main" "git -C $RREL grep -e foo -e origin/main" $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> grep, a local branch" "git -C $RREL grep foo main"            $FC "$RPROJ"
rgate 0 "fact-checker: git status in this repo still passes" "git status --short"                   $FC "$RPROJ"
rgate 2 "fact-checker: git log > scratchpad file"     "git log > $RSCR/adv/l.txt"                     $FC "$RPROJ"
rgate 0 "fact-checker: git show 2>/dev/null"          "git -C $RREL show origin/main:x 2>/dev/null"   $FC "$RPROJ"
rgate 2 "fact-checker: git fetch"                     "git fetch origin main"                         $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> fetch"        "git -C $RREL fetch origin main"                $FC "$RPROJ"
rgate 2 "fact-checker: the readiness fetch line"      "git -C $RREL -c core.hooksPath=/dev/null fetch origin main" $FC "$RPROJ"
rgate 2 "fact-checker: git -C <unlisted> show"        "git -C $RUNL show origin/main:x"               $FC "$RPROJ"
rgate 2 "fact-checker: -C <related>/.. into an unlisted repo" "git -C $RREL/../$(basename "$RUNL") show HEAD:x" $FC "$RPROJ"
rgate 2 "fact-checker: -C a listed path that is missing" "git -C /srv/nowhere-related log"           $FC "$RPROJ"
rgate 2 "fact-checker: -C a worktree of another repo" "git -C $RWTX/fake log"                          $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> checkout x"   "git -C $RREL checkout x"                       $FC "$RPROJ"
rgate 2 "fact-checker: git -C <related> pull"         "git -C $RREL pull"                             $FC "$RPROJ"
rgate 2 "fact-checker: git grep -O"                   "git -C $RREL grep -O sh foo origin/main"       $FC "$RPROJ"
rgate 2 "fact-checker: cat (non-git)"                 "cat src/x.ts"                                  $FC "$RPROJ"
rgate 2 "fact-checker: ls (non-git)"                  "ls"                                            $FC "$RPROJ"
rgate 2 "fact-checker: git log | head (non-git segment)" "git log --oneline | head -5"                $FC "$RPROJ"
rgate 2 "fact-checker: node scratchpad script"        "node $RSCR/adv/p.js"                           $FC "$RPROJ"
rgate 2 "fact-checker: cd <root> && git log"          "cd $RPROJ && git log"                          $FC "$RPROJ"
rgate 2 "fact-checker: git from an unlisted cwd"      "git log"                                       $FC "$RUNL"
rgate 0 "hunter: git -C <unlisted> still passes"      "git -C $RUNL log"                              adversarial-reviewer "$RPROJ"
# final review (I1): a folder inside a related repo is that repo (the deeper of the root and a related path
# wins); git grep there takes an origin/ tree-ish of plain characters with `--` right after it (git then
# refuses a word that is no ref), and no backslash; the root listed in related_repos is still this repo
mkdir -p "$RREL/sub" "$RPROJ/vendor/inrel/sub"
rgate 2 "fact-checker: a folder inside a related repo under the root: status" "git -C $RPROJ/vendor/inrel/sub status" $FC "$RPROJ"
rgate 2 "fact-checker: a folder inside a related repo: diff"     "git -C $RREL/sub diff"                         $FC "$RPROJ"
rgate 2 "fact-checker: a folder inside a related repo: ls-files" "git -C $RREL/sub ls-files -m"                 $FC "$RPROJ"
rgate 0 "fact-checker: a folder inside a related repo: show"     "git -C $RREL/sub show origin/main:x"           $FC "$RPROJ"
rgate 2 "fact-checker: related grep foo\\ origin/main (one word to bash)" "git -C $RREL grep foo\\ origin/main" $FC "$RPROJ"
rgate 2 "fact-checker: related grep foo\\ origin/main --"       "git -C $RREL grep foo\\ origin/main --"       $FC "$RPROJ"
rgate 2 "fact-checker: related grep origin/main2 (a path without --)" "git -C $RREL grep foo origin/main2"      $FC "$RPROJ"
rgate 2 "fact-checker: related grep 'origin/*'"                  "git -C $RREL grep foo 'origin/*'"              $FC "$RPROJ"
rgate 2 "fact-checker: related grep 'origin/*' --"               "git -C $RREL grep foo 'origin/*' --"           $FC "$RPROJ"
rgate 2 "fact-checker: related grep, a flag between tree-ish and --" "git -C $RREL grep foo origin/main -n --"  $FC "$RPROJ"
rgate 2 "fact-checker: related grep, a redirect before --"       "git -C $RREL grep -n foo origin/main 2>/dev/null" $FC "$RPROJ"
rgate 0 "fact-checker: related grep, -- then a redirect (the agent file's form)" "git -C $RREL grep -n foo origin/main -- 2>/dev/null" $FC "$RPROJ"
rgate 0 "fact-checker: related grep origin/<b> -- <path>"        "git -C $RREL grep -n foo origin/main -- src"   $FC "$RPROJ"
# wave 2 (B1, acceptance 2026-12-14): in a related repo every revision is the fetched ref, origin/<branch> of a
# branch configured for that path (two entries may share a path), with ~n, ^n or :<path> after it. Another
# ref, --all and its kin, HEAD, a log/show/ls-tree/rev-parse naming no revision, or a hash is denied, but for
# merge-base --is-ancestor <hash> origin/<branch> and show <hash> / log -1 <hash> (reading a commit).
rgproj "[{\"name\": \"other\", \"path\": \"$RREL\", \"branch\": \"main\"}, {\"name\": \"other-prd\", \"path\": \"$RREL/\", \"branch\": \"release/2.x\"}, {\"name\": \"rel\", \"path\": \"../$(basename "$RREL2")\", \"branch\": \"main\"}]"
mkdir -p "$RREL/.git"   # fix round 2: a hash form needs a git dir the gate can read; one without fails closed (rows below)
rgate 0 "B1: related log origin/main -- <file>"            "git -C $RREL log origin/main -- docs/a.md"                 $FC "$RPROJ"
rgate 0 "B1: related log -1 --format origin/main~2"       "git -C $RREL log -1 --format=%h origin/main~2"             $FC "$RPROJ"
rgate 0 "B1: related show origin/main^2"                  "git -C $RREL show origin/main^2"                           $FC "$RPROJ"
rgate 0 "B1: related show origin/main~1:<path>"           "git -C $RREL show origin/main~1:docs/a.md"                 $FC "$RPROJ"
rgate 0 "B1: the second branch configured for the path"   "git -C $RREL show origin/release/2.x:docs/a.md"            $FC "$RPROJ"
rgate 0 "B1: grep on the second configured branch"        "git -C $RREL grep -n foo origin/release/2.x --"            $FC "$RPROJ"
rgate 0 "B1: rev-parse --verify origin/<b>"               "git -C $RREL rev-parse --verify origin/release/2.x"        $FC "$RPROJ"
rgate 0 "B1: ls-tree origin/<b> <path>"                   "git -C $RREL ls-tree -r --name-only origin/main docs"      $FC "$RPROJ"
rgate 0 "B1: merge-base --is-ancestor <hash> origin/<b>"  "git -C $RREL merge-base --is-ancestor 4fe3a1c9 origin/main" $FC "$RPROJ"
rgate 0 "B1: show <hash> (reading a commit)"              "git -C $RREL show 4fe3a1c9"                                $FC "$RPROJ"
rgate 0 "B1: show --stat <hash>"                          "git -C $RREL show --stat 4fe3a1c9"                         $FC "$RPROJ"
rgate 0 "B1: log -1 --format <hash>"                      "git -C $RREL log -1 --format=%cs 4fe3a1c9"                 $FC "$RPROJ"
rgate 0 "B1: show origin/main:x 2>/dev/null"              "git -C $RREL show origin/main:x 2>/dev/null"               $FC "$RPROJ"
rgate 2 "B1: a branch not configured for the path"        "git -C $RREL show origin/master:docs/a.md"                 $FC "$RPROJ"
rgate 2 "B1: a branch configured for another path"        "git -C $RREL2 log -1 origin/release/2.x"                   $FC "$RPROJ"
rgate 2 "B1: grep on a branch not configured"             "git -C $RREL grep -n foo origin/master --"                 $FC "$RPROJ"
rgate 2 "B1: a local branch"                              "git -C $RREL log -1 main"                                  $FC "$RPROJ"
rgate 2 "B1: a tag-like ref"                              "git -C $RREL show v1.2:docs/a.md"                          $FC "$RPROJ"
rgate 2 "B1: origin/<b>/<more> (another ref)"             "git -C $RREL log -1 origin/main/x"                         $FC "$RPROJ"
rgate 2 "B1: log --all"                                   "git -C $RREL log --all -- docs/a.md"                       $FC "$RPROJ"
rgate 2 "B1: log --branches"                              "git -C $RREL log --branches -1"                            $FC "$RPROJ"
rgate 2 "B1: log --remotes"                               "git -C $RREL log --remotes -1"                             $FC "$RPROJ"
rgate 2 "B1: log --tags"                                  "git -C $RREL log --tags -1"                                $FC "$RPROJ"
rgate 2 "B1: log --glob="                                 "git -C $RREL log --glob=origin/* -1"                       $FC "$RPROJ"
rgate 2 "B1: log --al (a prefix of --all)"                "git -C $RREL log --al -1"                                  $FC "$RPROJ"
rgate 2 "B1: log -g (reflog)"                             "git -C $RREL log -g -1 origin/main"                        $FC "$RPROJ"
rgate 2 "B1: rev-parse --all"                             "git -C $RREL rev-parse --all"                              $FC "$RPROJ"
rgate 2 "B1: show HEAD:<path>"                            "git -C $RREL show HEAD:docs/a.md"                          $FC "$RPROJ"
rgate 2 "B1: log HEAD"                                    "git -C $RREL log -1 HEAD"                                  $FC "$RPROJ"
rgate 2 "B1: merge-base origin/main HEAD"                 "git -C $RREL merge-base origin/main HEAD"                  $FC "$RPROJ"
rgate 2 "B1: bare log (reads HEAD)"                       "git -C $RREL log -1"                                       $FC "$RPROJ"
rgate 2 "B1: bare log -- <file> (reads HEAD)"             "git -C $RREL log -- docs/a.md"                             $FC "$RPROJ"
rgate 2 "B1: bare show"                                   "git -C $RREL show"                                         $FC "$RPROJ"
rgate 2 "B1: bare ls-tree"                                "git -C $RREL ls-tree -r --name-only"                       $FC "$RPROJ"
rgate 2 "B1: bare rev-parse"                              "git -C $RREL rev-parse --show-toplevel"                    $FC "$RPROJ"
rgate 2 "B1: a path without -- (read as a revision)"      "git -C $RREL log origin/main docs/a.md"                    $FC "$RPROJ"
rgate 2 "B1: an option value in its own word"             "git -C $RREL log -n 5 origin/main"                         $FC "$RPROJ"
rgate 2 "B1: a range"                                     "git -C $RREL log origin/main..HEAD"                        $FC "$RPROJ"
rgate 2 "B1: a reflog entry"                              "git -C $RREL show origin/main@{1}"                         $FC "$RPROJ"
rgate 2 "B1: show <hash>:<path>"                          "git -C $RREL show 4fe3a1c9:docs/a.md"                      $FC "$RPROJ"
rgate 2 "B1: show <hash> <hash>"                          "git -C $RREL show 4fe3a1c9 5ab0c2d1"                       $FC "$RPROJ"
rgate 2 "B1: log <hash> without -1"                       "git -C $RREL log 4fe3a1c9"                                 $FC "$RPROJ"
rgate 2 "B1: log -2 <hash>"                               "git -C $RREL log -2 4fe3a1c9"                              $FC "$RPROJ"
rgate 2 "B1: ls-tree <hash>"                              "git -C $RREL ls-tree -r 4fe3a1c9"                          $FC "$RPROJ"
rgate 2 "B1: merge-base <hash> origin/<b> (no --is-ancestor)" "git -C $RREL merge-base 4fe3a1c9 origin/main"         $FC "$RPROJ"
rgate 2 "B1: merge-base --is-ancestor origin/<b> <hash>"  "git -C $RREL merge-base --is-ancestor origin/main 4fe3a1c9" $FC "$RPROJ"
rgate 2 "B1: merge-base --is-ancestor <hash> origin/master" "git -C $RREL merge-base --is-ancestor 4fe3a1c9 origin/master" $FC "$RPROJ"
rgate 2 "B1: rev-parse <hash>"                            "git -C $RREL rev-parse 4fe3a1c9"                           $FC "$RPROJ"
# fix round 1 (M1): merge-base takes no option but --is-ancestor and no --; the log hash form takes one count
# and it is 1; --fork-point, --ancestry-path, --merge read other refs; a hash is 7 to 40 hex digits and is denied
# when a branch or tag of that repo has that name (loose or packed); grep's tree-ish takes ~n / ^n too
mkdir -p "$RREL/.git/refs/heads" "$RREL/.git/refs/tags"; : > "$RREL/.git/refs/heads/1234abcd"; : > "$RREL/.git/refs/tags/deadbeef0"
printf '# pack-refs with: peeled\n0000000000000000000000000000000000000000 refs/heads/feature/cafe1234\n' > "$RREL/.git/packed-refs"
rgate 2 "M1: merge-base origin/<b> -- HEAD"               "git -C $RREL merge-base origin/main -- HEAD"               $FC "$RPROJ"
rgate 2 "M1: merge-base --fork-point origin/<b>"          "git -C $RREL merge-base --fork-point origin/main"           $FC "$RPROJ"
rgate 2 "M1: merge-base --octopus (any option but --is-ancestor)"    "git -C $RREL merge-base --octopus origin/main origin/main~1" $FC "$RPROJ"
rgate 2 "M1: log -1 -n50 <hash>"                          "git -C $RREL log -1 -n50 4fe3a1c9"                         $FC "$RPROJ"
rgate 2 "M1: log -1 --max-count=50 <hash>"                "git -C $RREL log -1 --max-count=50 4fe3a1c9"               $FC "$RPROJ"
rgate 2 "M1: log -1 -2 <hash>"                            "git -C $RREL log -1 -2 4fe3a1c9"                           $FC "$RPROJ"
rgate 2 "M1: log -1 -n1 <hash> (two count options)"       "git -C $RREL log -1 -n1 4fe3a1c9"                          $FC "$RPROJ"
rgate 0 "M1: log -n1 <hash>"                              "git -C $RREL log -n1 4fe3a1c9"                             $FC "$RPROJ"
rgate 0 "M1: log --max-count=1 --format=%cs <hash>"       "git -C $RREL log --max-count=1 --format=%cs 4fe3a1c9"      $FC "$RPROJ"
rgate 2 "M1: log --ancestry-path=HEAD origin/<b>"         "git -C $RREL log --ancestry-path=HEAD origin/main"         $FC "$RPROJ"
rgate 2 "M1: log --merge origin/<b>"                      "git -C $RREL log --merge -1 origin/main"                   $FC "$RPROJ"
rgate 2 "M1: show <4 hex> (too short for a hash)"         "git -C $RREL show 1234"                                    $FC "$RPROJ"
rgate 0 "M1: show <7 hex>"                                "git -C $RREL show 4fe3a1c"                                 $FC "$RPROJ"
rgate 2 "M1: show <a branch named like a hash>"           "git -C $RREL show 1234abcd"                                $FC "$RPROJ"
rgate 2 "M1: log -1 <a tag named like a hash>"            "git -C $RREL log -1 deadbeef0"                             $FC "$RPROJ"
rgate 2 "M1: show <a packed branch named like a hash>"    "git -C $RREL show cafe1234"                                $FC "$RPROJ"
rgate 2 "M1: merge-base --is-ancestor <branch named like a hash>" "git -C $RREL merge-base --is-ancestor 1234abcd origin/main" $FC "$RPROJ"
rgate 0 "M1: grep origin/<b>~4 --"                        "git -C $RREL grep -n foo origin/main~4 --"                 $FC "$RPROJ"
rgate 0 "M1: grep origin/<b>^2:<dir> --"                  "git -C $RREL grep -n foo origin/main^2:src --"             $FC "$RPROJ"
rgate 2 "M1: grep origin/<b>~ HEAD"                       "git -C $RREL grep -n foo origin/main~HEAD --"              $FC "$RPROJ"
# fix round 2: hashOk fails closed: a reftable repo, and a related path with no .git that is not a bare repo
# (a folder inside a repo), allow no hash form; a bare repo (HEAD in the path itself) is read for refs
mkdir -p "$RREL/.git/reftable"
rgate 2 "R2: show <hash> in a reftable repo"               "git -C $RREL show 4fe3a1c9"                                $FC "$RPROJ"
rmdir "$RREL/.git/reftable"
rgate 2 "R2: show <hash> where no git dir can be read"     "git -C $RREL2 show 4fe3a1c9"                               $FC "$RPROJ"
printf 'ref: refs/heads/main\n' > "$RREL2/HEAD"; mkdir -p "$RREL2/refs/heads"; : > "$RREL2/refs/heads/1234cdef0"
rgate 0 "R2: show <hash> in a bare repo"                   "git -C $RREL2 show 4fe3a1c9"                               $FC "$RPROJ"
rgate 2 "R2: show <a branch named like a hash> in a bare repo" "git -C $RREL2 show 1234cdef0"                         $FC "$RPROJ"
rm -rf "$RREL2/HEAD" "$RREL2/refs"
rm -rf "$RREL/.git"
rgate 0 "B1: this repo keeps HEAD and bare log"           "git log -1"                                                $FC "$RPROJ"
rgate 0 "B1: this repo keeps show HEAD:<path>"            "git show HEAD:src/x.ts"                                    $FC "$RPROJ"
rgproj "[{\"name\": \"self\", \"path\": \"$RPROJ\", \"branch\": \"main\"}, {\"name\": \"other\", \"path\": \"$RREL\", \"branch\": \"main\"}]"
rgate 0 "fact-checker: the root listed as related: git -C <root> diff (step 1)" "git -C $RPROJ diff abc123 -- . ':!.claude'" $FC "$RPROJ"
rgate 0 "fact-checker: the root listed as related: git -C <root> ls-files (step 1)" "git -C $RPROJ ls-files --others --exclude-standard -- . ':!.claude'" $FC "$RPROJ"
rgate 0 "fact-checker: the root listed as related: git diff from the root" "git diff abc123 -- . ':!.claude'"   $FC "$RPROJ"
rgate 2 "fact-checker: the root listed as related: another related repo still denies status" "git -C $RREL status" $FC "$RPROJ"
rgproj null
rgate 2 "fact-checker: related_repos null → -C <former related> denied" "git -C $RREL log"           $FC "$RPROJ"
rgate 0 "fact-checker: related_repos null → git log here passes" "git log -1"                        $FC "$RPROJ"
rm -rf "$RREL" "$RREL2" "$RUNL" "$RWTX" "$RPROJ/.git" "$RPROJ/.claude/project.md"
printf 'not-json' | "$RGATE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "[review-bash] malformed JSON → deny" || fail "[review-bash] malformed JSON → deny"
printf '' | "$RGATE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "[review-bash] empty input → deny" || fail "[review-bash] empty input → deny"
grep -qF 'review-bash-gate.sh' "$H/settings.json" && ok "settings.json registers review-bash-gate on PreToolUse(Bash)" || fail "settings.json does not register review-bash-gate.sh (a frontmatter hook never fires for PreToolUse: measured 2026-10-22)"
for a in adversarial-reviewer review-judge fact-checker; do
  awk 'NR==1&&/^---$/{f=1;next} f&&/^---$/{exit} f' "$H/agents/$a.md" 2>/dev/null | grep -qF 'hooks:' \
    && fail "$a frontmatter carries a hooks: block (never fires for PreToolUse; register in settings.json)" || ok "$a frontmatter has no hooks: block"
done
grep -qF 'review-bash-gate.sh' "$HM" && ok "harness-maintenance.md Hooks table names review-bash-gate.sh" || fail "harness-maintenance.md Hooks table lacks review-bash-gate.sh"
grep -F '`review-bash-gate.sh`' "$HM" | grep -qF '`fact-checker`' && ok "harness-maintenance.md Hooks row: review-bash-gate.sh gates fact-checker" || fail "harness-maintenance.md Hooks row for review-bash-gate.sh does not name fact-checker"
# fix round 1 (Minor 8): the row names what the gate gives fact-checker, and its denials point at its own file
HMRB=$(grep -F '`review-bash-gate.sh`' "$HM")
{ printf '%s' "$HMRB" | grep -qF '`ls-tree`' && printf '%s' "$HMRB" | grep -qF '`merge-base`' && printf '%s' "$HMRB" | grep -qF 'related_repos'; } \
  && ok "harness-maintenance.md Hooks row: fact-checker's git list (ls-tree; the related-repo list to merge-base)" || fail "harness-maintenance.md Hooks row lacks fact-checker's ls-tree or its related-repo list"
RGERR=$(printf '{"tool_name":"Bash","agent_type":"fact-checker","tool_input":{"command":"cat x"}}' | "$RGATE" 2>&1 >/dev/null)
printf '%s' "$RGERR" | grep -qF 'agents/fact-checker.md § Boundaries' && ok "review-bash-gate: a fact-checker denial points at agents/fact-checker.md § Boundaries" || fail "review-bash-gate: a fact-checker denial does not point at agents/fact-checker.md § Boundaries: $RGERR"
RGERR=$(printf '{"tool_name":"Bash","agent_type":"adversarial-reviewer","tool_input":{"command":"curl x"}}' | "$RGATE" 2>&1 >/dev/null)
printf '%s' "$RGERR" | grep -qF 'adversarial-review.md § Tool boundaries' && ok "review-bash-gate: a hunter denial still points at adversarial-review.md § Tool boundaries" || fail "review-bash-gate: a hunter denial lost its policy pointer: $RGERR"

rm -rf "$RPROJ"
echo "== 3. Config validity =="
check ".claude/settings.json parses" node -e "JSON.parse(require('fs').readFileSync('$H/settings.json','utf8'))"
if [ -f "$ROOT/.mcp.json" ]; then
  check ".mcp.json parses" node -e "JSON.parse(require('fs').readFileSync('$ROOT/.mcp.json','utf8'))"
else echo "  SKIP  no .mcp.json"; fi
if [ -f "$H/project.md" ]; then
  check "project.md has a parseable json harness block" node -e "
    const m=require('fs').readFileSync('$H/project.md','utf8').match(/\\x60\\x60\\x60json harness\\s*\\n([\\s\\S]*?)\\n\\x60\\x60\\x60/);
    if(!m) process.exit(1); JSON.parse(m[1]);"
  n=$(grep -c 'TODO' "$H/project.md"); [ "$n" -gt 0 ] && echo "  NOTE  project.md still has $n TODO line(s): agents treat those facts as unavailable"
  # the settings' own check (2026-12-23): each FAIL line it prints counts; it prints nothing when all is well
  SETO=$(node "$H/scripts/settings-check.cjs" 2>&1); SETRC=$?; [ -n "$SETO" ] && printf '%s\n' "$SETO"
  SETN=$(printf '%s\n' "$SETO" | grep -c '^  FAIL  settings: '); FAILS=$((FAILS + SETN))
  if [ "$SETRC" = 0 ]; then ok "settings-check.cjs: every setting of project.md can be used"; elif [ "$SETN" = 0 ]; then fail "settings-check.cjs exited $SETRC without a FAIL line"; fi
else echo "  SKIP  no project.md (harness repo, or not installed yet)"; fi
check "git-guard registered in settings" grep -q "git-guard.sh" "$H/settings.json"
check "session-context registered in settings" grep -q "session-context.sh" "$H/settings.json"

echo "== 4. Doc drift greps =="
LIVE="$H/agents/ $H/commands/ $H/rules/"
if grep -rq "claude_ai_Atlassian_Rovo" $LIVE; then
  fail "dead Rovo tool names in live prompt files"
else
  ok "no dead Rovo tool names in agents/commands/rules"
fi
# Relative links in harness markdown must resolve (project.md may be absent in the harness repo).
dead_links() { # dead_links <dir>: "<file> -> <link>" per relative markdown link under <dir> that does not resolve
  (cd "$1" && find . -name '*.md' -not -path './investigations/*' -not -path './specs/*' -not -path './runs/*' -not -path './.harness-retired/*' -not -path './worktrees/*' | while read -r f; do
    d=$(dirname "$f"); grep -o -E '\]\((\.{1,2}/[^)#]+)' "$f" | sed 's/](//' | while read -r l; do
      case "$l" in */project.md) continue;; esac; [ -e "$d/$l" ] || echo "$f -> $l"; done; done)
}
DEAD=$(dead_links "$H")
# 2026-12-03: a Claude Code worktree under .claude/worktrees/ is a whole checkout of the repo; its own
# .claude/ was linted as if it were this harness's, and its repo-relative links failed (7 FAILs in a project)
WT=$(mktemp -d); mkdir -p "$WT/worktrees/x/.claude/rules" "$WT/rules"
printf '[gone](../../src/nope.ts)\n' > "$WT/worktrees/x/.claude/rules/a.md"; printf '[gone](../nope.md)\n' > "$WT/rules/b.md"
[ "$(dead_links "$WT")" = './rules/b.md -> ../nope.md' ] && ok "dead_links skips .claude/worktrees/ and still reports the harness's own dead link" || fail "dead_links: worktrees not skipped or own link missed: '$(dead_links "$WT" | paste -sd';')'"
rm -rf "$WT"
[ -z "$DEAD" ] && ok "no dead relative links in harness markdown" || { fail "dead relative links:"; echo "$DEAD" | sed 's/^/         /'; }
echo "== 5. Contract linter (agent files ↔ team-contract.md) =="
WF="$H/guides/ai-workflow.md"; TC="$H/guides/team-contract.md"   # the status block and message shapes moved to team-contract.md (2026-12-08)
pair() { # pair <token> <agent-file-basename>
  local tok="$1" agent="$H/agents/$2"
  if grep -q "$tok" "$TC" && grep -q "$tok" "$agent"; then
    ok "'$tok' in team-contract.md + $2"
  else
    fail "'$tok' missing from team-contract.md or $2"
  fi
}
pair "spec_path" planner.md
pair "plan_path" planner.md
pair "SPEC_READY" planner.md
pair "NEEDS_CLARIFICATION" planner.md
pair "test_result" coder.md
pair "build_result" coder.md
pair "changed_files" coder.md
pair "IMPLEMENTED" coder.md
pair "BLOCKED" coder.md
pair "scenarios_run" tester.md
pair "BUGS_FOUND" tester.md
pair "findings" reviewer.md
pair "APPROVED" reviewer.md
pair "CHANGES_REQUESTED" reviewer.md
pair "blocker | major | minor | nit" reviewer.md
if grep -q "lint_result" "$WF" "$TC" "$H/agents/coder.md"; then
  fail "retired field 'lint_result' still referenced"
else
  ok "retired field 'lint_result' fully gone"
fi
# readiness Task 4: Coder's second findings-only input, beside the gate's, with the same discipline
CDI=$(sed -n '/^## Input/,/^## Procedure/p' "$H/agents/coder.md" | tr '\n' ' ' | sed 's/  */ /g')
CDF=$(printf '%s' "$CDI" | grep -oE '\*\*`FIX FROM ADVERSARIAL REVIEW`\*\*.{0,600}' | head -1)
printf '%s' "$CDF" | grep -qF '**`FIX FROM READINESS`** with a `readiness_file` path' \
  && ok "coder.md § Input lists FIX FROM READINESS (readiness_file) beside FIX FROM ADVERSARIAL REVIEW" || fail "coder.md § Input does not list FIX FROM READINESS with a readiness_file beside FIX FROM ADVERSARIAL REVIEW"
for tok in 'never edit the readiness file' 'kills the named mutant' 'corrected doc line' 'never sent to Coder' 'A `never-fails` finding is fixed by strengthening that test'; do
  printf '%s' "$CDI" | grep -qF -- "$tok" && ok "coder.md § Input, FIX FROM READINESS: '$tok'" || fail "coder.md § Input, FIX FROM READINESS lacks '$tok'"
done
sed -n '/^## Procedure/,/^## Bash whitelist/p' "$H/agents/coder.md" | tr '\n' ' ' | grep -qF '`FIX FROM READINESS`' \
  && ok "coder.md § Procedure handles a FIX FROM READINESS findings[] like the gate's" || fail "coder.md § Procedure never names FIX FROM READINESS"
# Staleness sweep, 2026-10-16: each line guards a defect found in the feature agents that day.
AGD="$H/agents"
for pin in coder:claude-opus-5-5 reviewer:claude-opus-5-5; do   # the owner 2026-10-16: opus+ for code and review
  a="${pin%%:*}"; m="${pin#*:}"
  [ "$(sed -n 's/^model: //p' "$AGD/$a.md" | head -1)" = "$m" ] && ok "$a model $m" || fail "$a model is not $m"
done
# Tool names the MCPs no longer expose (an unknown name silently drops the tool from the agent).
for stale in take_memory_snapshot getConfluencePage searchConfluenceUsingCql atlassian__fetch TodoWrite; do
  if grep -l "^tools:.*$stale" "$AGD"/*.md >/dev/null 2>&1; then
    fail "stale tool name '$stale' in: $(grep -l "^tools:.*$stale" "$AGD"/*.md | xargs -n1 basename | tr '\n' ' ')"
  else ok "no agent lists stale tool '$stale'"; fi
done
grep -q "4-agent" "$AGD"/*.md && fail "an agent still says '4-agent' (harness has two teams)" || ok "no agent says '4-agent'"
grep -q 'leave it running' "$AGD/tester.md" && fail "tester still leaves yarn dev running (collides with Coder's build)" || ok "tester stops the server it started"

echo "== 5b. Research contract linter (agent files ↔ research-workflow.md) =="
RW="$H/guides/research-workflow.md"
AG="${HC_AGENTS_DIR:-$H/agents}"
check "guides/research-workflow.md exists" test -f "$RW"
check "ai-workflow.md points to research-workflow.md" grep -q "research-workflow.md" "$WF"

is_stub()  { grep -q '^> \*\*STUB (' "$1"; }
tools_of() { sed -n 's/^tools: //p' "$1" | head -1; }
model_of() { sed -n 's/^model: //p' "$1" | head -1; }
has_tool() { tools_of "$1" | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep -qx "$2"; }

BROKEN=""
RESEARCH_AGENTS="research-lead incident-investigator repro-driver searcher web-reader designer writer research-critic research-judge"
for a in $RESEARCH_AGENTS; do
  f="$AG/$a.md"
  if [ ! -f "$f" ]; then fail "$a.md missing"; continue; fi
  if [ -z "$(tools_of "$f")" ]; then fail "$a.md has no single-line 'tools:' frontmatter"; BROKEN="$BROKEN $a"; fi
  case "$(tools_of "$f")" in *'*'*) fail "$a.md tool list contains '*' (wildcard — boundaries unenforceable)"; BROKEN="$BROKEN $a";; esac
done
# usable <agent>: file exists and its tool list could be read — otherwise its boundary checks
# would print PASS for tools it may well have, so they're skipped (it already FAILed above)
usable() { case " $BROKEN " in *" $1 "*) return 1;; esac; [ -f "$AG/$1.md" ]; }
check "commands/research.md exists" test -f "$H/commands/research.md"
for h in "## Framing" "## Running the team"; do   # sections /research dereferences by name
  check "research-lead.md has '$h'" grep -qxF "$h" "$AG/research-lead.md"
done

rtok() { # rtok <token> <agent> — contract token must appear in both files; stubs skip
  local f="$AG/$2.md"
  [ -f "$f" ] || return 0   # missing file already failed above
  if is_stub "$f"; then echo "  SKIP  (stub) '$1' in $2.md"; return 0; fi
  # -w: '_' is a word character, so NOT_REPRODUCED does not satisfy REPRODUCED
  if grep -qw "$1" "$RW" && grep -qw "$1" "$f"; then ok "'$1' in research-workflow.md + $2.md"
  else fail "'$1' missing from research-workflow.md or $2.md"; fi
}
rtok "AWAITING_HUMAN" research-lead
rtok "AWAITING_HUMAN" repro-driver
rtok "AWAITING_HUMAN" incident-investigator
rtok "AWAITING_HUMAN" designer
rtok "DIAGNOSED" incident-investigator
rtok "REPRODUCED" repro-driver
rtok "FOUND" searcher
rtok "GATHERED" web-reader
rtok "CANVAS_READY" designer
rtok "COPY_READY" writer
rtok "positive_control" searcher
rtok "positive_control" repro-driver
rtok "FINDINGS" research-critic
rtok "UPHELD" research-judge

for a in research-lead incident-investigator; do
  for t in Agent Write Edit; do
    usable "$a" && { has_tool "$AG/$a.md" "$t" && ok "$a has $t" || fail "$a lacks $t"; }
  done
done
for a in repro-driver searcher web-reader writer; do
  for t in Agent Write Edit; do
    usable "$a" && { has_tool "$AG/$a.md" "$t" && fail "$a must not have $t" || ok "$a has no $t"; }
  done
done
usable designer && { has_tool "$AG/designer.md" Agent && fail "designer must not have Agent" || ok "designer has no Agent"; }
# The lead spot-checks web-reader quotes itself (2026-10-15).
usable research-lead && { has_tool "$AG/research-lead.md" WebFetch && ok "research-lead has WebFetch" || fail "research-lead lacks WebFetch"; }
# The lead searches via searcher or pinned `git grep`, never its own Grep/Glob (2026-10-16).
for t in Grep Glob; do
  usable research-lead && { has_tool "$AG/research-lead.md" "$t" && fail "research-lead must not have $t (search via searcher)" || ok "research-lead has no $t"; }
done
# The critique's critic and judge re-open evidence; they never write, dispatch or message
# (2026-10-27). Their Bash is gated by review-bash-gate.sh, so they are not in the no-Bash loop.
for a in research-critic research-judge; do
  for t in Agent Write Edit Grep Glob SendMessage; do
    usable "$a" && { has_tool "$AG/$a.md" "$t" && fail "$a must not have $t" || ok "$a has no $t"; }
  done
  for t in WebFetch Bash; do
    usable "$a" && { has_tool "$AG/$a.md" "$t" && ok "$a has $t" || fail "$a lacks $t"; }
  done
done
# Confluence drafts: research-lead only, gated by its own frontmatter hook (2026-10-15).
AT=mcp__plugin_atlassian_atlassian__
for a in $RESEARCH_AGENTS; do
  usable "$a" || continue
  for t in executeWrite executeDestructive; do
    has_tool "$AG/$a.md" "$AT$t" && fail "$a must not have $t (gateway to every Atlassian write)" || ok "$a has no $t"
  done
  [ "$a" = research-lead ] && continue
  for t in createConfluenceContent updateConfluenceContent; do
    has_tool "$AG/$a.md" "$AT$t" && fail "$a must not have $t (Confluence drafts are research-lead's)" || ok "$a has no $t"
  done
done
if usable research-lead && { has_tool "$AG/research-lead.md" "${AT}createConfluenceContent" || has_tool "$AG/research-lead.md" "${AT}updateConfluenceContent"; }; then
  # the gate must sit in the lead's own frontmatter (between the first two --- lines)
  awk 'NR==1&&/^---$/{f=1;next} f&&/^---$/{exit} f' "$AG/research-lead.md" | grep -q 'confluence-draft-gate.sh' \
    && ok "research-lead frontmatter registers confluence-draft-gate" \
    || fail "research-lead has Confluence write tools but its frontmatter doesn't register confluence-draft-gate.sh"
fi
for a in searcher writer web-reader designer; do
  usable "$a" && { has_tool "$AG/$a.md" Bash && fail "$a must not have Bash" || ok "$a has no Bash"; }
done

for pin in research-lead:claude-opus-5-5 incident-investigator:claude-opus-5-5 designer:claude-opus-5-5 \
           writer:claude-opus-5-5 searcher:claude-haiku-5-5 web-reader:claude-haiku-5-5 repro-driver:claude-sonnet-5-5 \
           research-critic:claude-opus-5-5 research-judge:claude-opus-5-5; do
  a="${pin%%:*}"; m="${pin#*:}"
  [ -f "$AG/$a.md" ] && { [ "$(model_of "$AG/$a.md")" = "$m" ] && ok "$a model $m" || fail "$a model is '$(model_of "$AG/$a.md")', expected $m"; }
done

echo "== 5c. Quote verification + standalone delegation (2026-10-16) =="
# Offline: pages are data: URLs (Node's fetch reads them), so no network and no flakiness.
# What this can't prove: that the hook FIRES. Agent files load at session start, so test that
# with a fresh process, e.g. `claude -p --model claude-haiku-5-5 --allowedTools Agent,WebFetch
# "dispatch web-reader with <brief>"`, then look for the agent id in .claude/runs/quote-verify.log.
# The hand-back gate needs a BACKGROUND web-reader (it delivers through SubagentHandback): look
# for "<id> PASS <n> sources (handback)" or a BLOCK line naming the SubagentHandback message.
VQ="$H/scripts/verify-quote.sh"
QG="$H/hooks/quote-verify-gate.sh"
for f in "$VQ" "$QG"; do
  check "$(basename "$f") exists+executable" test -x "$f"
  check "$(basename "$f") bash syntax" bash -n "$f"
done
check "vendored js-yaml loads (hook parses the status block)" node -e "require('$H/vendor/js-yaml.min.cjs').load('a: 1')"
PAGE='<html><body><h1>Version support</h1><p>The <code>getFoo</code> function can only be exported from a <strong>page</strong>. It runs on the server and never in the browser, which is why secrets are safe there.</p><table><tr><td>v10.x</td><td>Current</td><td>2026-02-06</td></tr><tr><td>v9.x</td><td>EOL</td><td>2024-04-05</td></tr></table><p>Padding text so the page clears the two hundred character floor for a JS-rendered shell.</p></body></html>'
DURL="data:text/html;charset=utf-8,$(node -e 'process.stdout.write(encodeURIComponent(process.argv[1]))' "$PAGE")"
vq() { # vq <expected-exit> <label> <quote>
  local got; "$VQ" "$DURL" "$3" >/dev/null 2>&1; got=$?
  [ "$got" -eq "$1" ] && ok "verify-quote: $2 → exit $got" || fail "verify-quote: $2 → exit $got, expected $1"
}
vq 0 "exact prose"                 'It runs on the server and never in the browser'
vq 0 "markdown code+bold"          'The `getFoo` function can only be exported from a **page**.'
vq 0 "markdown table row"          'v10.x | Current | 2026-02-06'
vq 1 "one word changed"            'It runs on the server and never in the client'
vq 1 "paraphrase"                  'getFoo may only be exported by pages'
vq 1 "case changed"                'it runs on the server and never in the browser'
vq 1 "table cell changed"          'v10.x | Current | 2026-02-07'
"$VQ" "data:text/html,<p>tiny</p>" "tiny" >/dev/null 2>&1; [ $? -eq 2 ] && ok "verify-quote: under-200-char page → UNCHECKABLE" || fail "verify-quote: tiny page not UNCHECKABLE"
"$VQ" onlyone >/dev/null 2>&1; [ $? -eq 64 ] && ok "verify-quote: usage → 64" || fail "verify-quote: usage exit"

QT=$(mktemp -d)
qg() { # qg <expected-exit> <label> <agent-id> <last_assistant_message>
  local got
  node -e 'process.stdout.write(JSON.stringify({agent_id:process.argv[1],hook_event_name:"SubagentStop",last_assistant_message:process.argv[2]}))' "$3" "$4" \
    | TMPDIR="$QT" QV_LOG="$QT/log" CLAUDE_PROJECT_DIR="$ROOT" "$QG" >/dev/null 2>&1
  got=$?
  [ "$got" -eq "$1" ] && ok "quote-gate: $2 → exit $got" || fail "quote-gate: $2 → exit $got, expected $1"
}
sb() { printf -- '---\nagent: web-reader\nstatus: GATHERED\npayload:\n  sources:\n    - url: "%s"\n      quote: "%s"\n  unverified: []\n---\n' "$DURL" "$1"; }
qg 0 "verbatim quote allows stop"       q1 "$(sb 'It runs on the server and never in the browser')"
qg 2 "paraphrase blocks"                q2 "$(sb 'getFoo may only be exported by pages')"
qg 2 "missing status block blocks"      q3 "Found it, see above."
qg 0 "empty sources[] allows stop"      q4 "$(printf -- '---\nagent: web-reader\nstatus: NOT_FOUND\npayload:\n  sources: []\n---\n')"
qg 2 "!!js/function tag is rejected"    q5 "$(printf -- "---\nagent: web-reader\npayload:\n  sources:\n    - url: !!js/function 'function(){require(\"fs\").writeFileSync(\"%s/pwned\",\"x\")}'\n      quote: x\n---\n" "$QT")"
[ -e "$QT/pwned" ] && fail "quote-gate: !!js/function EXECUTED (yaml.load not safe)" || ok "quote-gate: no code ran from !!js/function"
for i in 1 2 3; do qg 2 "cap: block $i/3" q6 "$(sb 'getFoo may only be exported by pages')"; done
qg 0 "cap: 4th stop escapes"            q6 "$(sb 'getFoo may only be exported by pages')"
grep -q "q6 ESCAPE" "$QT/log" 2>/dev/null && ok "quote-gate: escape is logged" || fail "quote-gate: escape not logged"
# 2026-11-04: background web-readers deliver through SubagentHandback, after which a Stop block
# changes nothing; quotes reached callers unchecked in five research runs (2026-10-21 to 11-04).
# The gate also runs as PreToolUse on SubagentHandback and reads tool_input.message.
qgh() { # qgh <expected-exit> <label> <agent-id> <handback message> [tool name]
  local got
  node -e 'process.stdout.write(JSON.stringify({agent_id:process.argv[1],hook_event_name:"PreToolUse",tool_name:process.argv[3],tool_input:{message:process.argv[2]}}))' "$3" "$4" "${5:-SubagentHandback}" \
    | TMPDIR="$QT" QV_LOG="$QT/log" CLAUDE_PROJECT_DIR="$ROOT" "$QG" >/dev/null 2>&1
  got=$?
  [ "$got" -eq "$1" ] && ok "quote-gate: $2 → exit $got" || fail "quote-gate: $2 → exit $got, expected $1"
}
qgh 0 "handback with a verbatim quote passes"      h1 "Summary for the caller.
$(sb 'It runs on the server and never in the browser')"
qgh 2 "handback with a paraphrase blocks"          h2 "$(sb 'getFoo may only be exported by pages')"
qgh 2 "handback without the status block blocks"   h3 "Status: GATHERED. Sources verified above."
qgh 0 "PreToolUse on another tool passes"          h4 "anything" WebFetch
qg 0 "Stop after a gated handback passes"          h1 "Report delivered."
qg 2 "Stop with no handback and no block blocks"   h5 "Report delivered."
qg 2 "sources[] as a placeholder string blocks"    q7 "$(printf -- '---\nagent: web-reader\nstatus: GATHERED\npayload:\n  sources: "see list above"\n---\n')"
qg 2 "payload without sources[] blocks"            q8 "$(printf -- '---\nagent: web-reader\nstatus: GATHERED\npayload:\n  unverified: []\n---\n')"
grep -q "q1 PASS 1 source" "$QT/log" 2>/dev/null && ok "quote-gate: a pass is logged with its count" || fail "quote-gate: a pass leaves no log line"
grep -q "q4 PASS 0 sources" "$QT/log" 2>/dev/null && ok "quote-gate: an empty pass is logged too" || fail "quote-gate: an empty pass leaves no log line"
grep -q "h1 PASS 1 source (handback)" "$QT/log" 2>/dev/null && ok "quote-gate: a handback pass names the handback" || fail "quote-gate: a handback pass is not logged as one"
rm -rf "$QT"

awk 'NR==1&&/^---$/{f=1;next} f&&/^---$/{exit} f' "$AG/web-reader.md" | grep -q 'quote-verify-gate.sh' \
  && ok "web-reader frontmatter registers quote-verify-gate" \
  || fail "web-reader frontmatter doesn't register quote-verify-gate.sh"
awk 'NR==1&&/^---$/{f=1;next} f&&/^---$/{exit} f' "$AG/web-reader.md" | tr '\n' ' ' | grep -qE 'PreToolUse: *- matcher: *"?SubagentHandback"? *hooks: *- type: command *command: *[^ ]*quote-verify-gate\.sh' \
  && ok "web-reader frontmatter gates SubagentHandback (PreToolUse)" \
  || fail "web-reader frontmatter doesn't gate SubagentHandback with quote-verify-gate.sh"
# 2026-11-04 live run: two quotes from a GitHub /blob/ page failed (HTML around the code), the
# raw.githubusercontent.com URL matched. web-reader cites raw file URLs for repo source files.
sed -n '/^## Quotes are checked$/,/^## Output$/p' "$AG/web-reader.md" | grep -qF 'raw.githubusercontent.com' \
  && sed -n '/^## Quotes are checked$/,/^## Output$/p' "$AG/web-reader.md" | grep -qF '/-/raw/' \
  && ok "web-reader § Quotes are checked: cite raw file URLs (GitHub and GitLab)" \
  || fail "web-reader § Quotes are checked lacks the raw-file-URL rule for GitHub/GitLab sources"
check "rules/delegation.md exists" test -f "$H/rules/delegation.md"
check "delegation.md indexed in .claude/CLAUDE.md" grep -q "rules/delegation.md" "$H/CLAUDE.md"
for a in searcher web-reader; do
  check "$a.md description names standalone dispatch (delegation.md)" \
    sh -c "sed -n 's/^description: //p' '$AG/$a.md' | grep -q 'delegation.md'"
done
check "research-workflow.md documents standalone use" grep -q "Standalone use" "$RW"

echo "== 5d. Runner: verbatim command runner (2026-10-19) =="
# What this can't prove: that runner REFUSES at runtime. Agent files load at session start, so test
# refusals with a fresh `claude -p` dispatch (delegation.md, "Runner briefs").
PT="$ROOT/project-template/project.md"   # exists in the harness source repo only, not once installed
if [ "$H" = "$ROOT/core" ] && [ -f "$PT" ]; then
  check "project template: Commands has a 'Writes files' column" grep -qF '| Purpose | Command | Notes | Writes files |' "$PT"
  check "project template: lint recipe names eslint-summary.cjs" grep -qF 'eslint-summary.cjs' "$PT"
else
  echo "  SKIP  project template checks (not the harness source repo)"
fi

# internal-reader (2026-12-29): reads private systems, so it must have no way to write or to send out.
# Its MCP tools are an allowlist of read verbs: a new write tool fails here whatever its name.
IR="$AG/internal-reader.md"
ir_bad() { # ir_bad <file>: every tool that is neither Read, Grep nor an MCP read
  tools_of "$1" | tr ',' '\n' | sed 's/^ *//; s/ *$//' \
    | grep -vxE 'Read|Grep|mcp__[A-Za-z0-9_]+__(slack_(search|read)_[a-z_]+|(get|list|search)[A-Za-z_]*)' | paste -sd' '
}
if [ -f "$IR" ] && [ -n "$(tools_of "$IR")" ]; then
  [ -z "$(ir_bad "$IR")" ] && ok "internal-reader has read tools only" || fail "internal-reader has tools that are not reads: $(ir_bad "$IR")"
  IRF=$(mktemp); IRM=""
  for t in Bash Write Agent WebFetch mcp__claude_ai_Slack__slack_send_message mcp__GitLab__save_note mcp__plugin_atlassian_atlassian__executeWrite '*'; do
    printf -- '---\ntools: Read, %s\n---\n' "$t" > "$IRF"; [ "$(ir_bad "$IRF")" = "$t" ] || IRM="$IRM $t"
  done
  rm -f "$IRF"
  [ -z "$IRM" ] && ok "internal-reader tool lint catches a write, shell, web or wildcard tool" || fail "internal-reader tool lint misses:$IRM"
  [ "$(model_of "$IR")" = claude-sonnet-5-6 ] && ok "internal-reader model claude-sonnet-5-6" || fail "internal-reader model is '$(model_of "$IR")'"
  check "internal-reader description names delegation.md" sh -c "sed -n 's/^description: //p' '$IR' | grep -q 'delegation.md'"
  check "internal-reader names research-discipline.md" grep -q 'research-discipline.md' "$IR"
  check "internal-reader requires a positive control" grep -q 'positive_control' "$IR"
else
  fail "internal-reader.md missing, or no single-line 'tools:' frontmatter"
fi
grep -qF '| `internal-reader` |' "$H/rules/delegation.md" && grep -qF '`internal-reader` quotes are checked by **no hook**' "$H/rules/delegation.md" \
  && ok "delegation.md has the internal-reader row and says its quotes are unchecked" || fail "delegation.md lacks the internal-reader row or the unchecked-quotes line"

RN="$AG/runner.md"
if [ -f "$RN" ]; then
  ok "agents/runner.md exists"
  [ "$(model_of "$RN")" = "claude-haiku-5-5" ] && ok "runner model claude-haiku-5-5" || fail "runner model is not claude-haiku-5-5"
  for t in Bash Read; do has_tool "$RN" "$t" && ok "runner has $t" || fail "runner lacks $t"; done   # Grep may be listed, but is absent at runtime (2026-10-19)
  for t in Write Edit Agent NotebookEdit; do has_tool "$RN" "$t" && fail "runner has $t (it must not edit files or dispatch)" || ok "runner has no $t"; done
  case "$(tools_of "$RN")" in *'*'*) fail "runner tool list contains '*'";; *) ok "runner tool list has no wildcard";; esac
  for tok in "verbatim" "--fix" "repo_root" "Writes files" "approval" "Never count" 'EPOCHREALTIME' 'Never depend on it' \
             'simple command' 'VAR=value' 'yarn run X' 'as many words as' '`..` segment' "can't be read" "cd '<repo_root>' && mkdir -p"; do
    grep -qF -- "$tok" "$RN" && ok "runner.md states '$tok'" || fail "runner.md lost '$tok'"
  done
  check "runner description names delegation.md" sh -c "sed -n 's/^description: //p' '$RN' | grep -q 'delegation.md'"
else
  fail "agents/runner.md missing"
fi
check "delegation.md has the runner row" grep -qF '| `runner` |' "$H/rules/delegation.md"
grep -qF 'A failed check comes back `FAILED`' "$H/rules/delegation.md" && fail "delegation.md says a failed check returns FAILED (runner returns DONE + fail verdict)" || ok "delegation.md doesn't contradict runner check semantics"
check "delegation.md: DONE doesn't mean the checks passed" grep -qF "doesn't mean the checks passed" "$H/rules/delegation.md"
check "delegation.md lint recipe includes untracked files" grep -qF 'git ls-files --others --exclude-standard' "$H/rules/delegation.md"
check "delegation.md has '## Runner briefs'" grep -qxF '## Runner briefs' "$H/rules/delegation.md"
check "autonomy.md scopes lint to the runner" grep -qF 'through the `runner` agent' "$H/rules/autonomy.md"
check "autonomy.md names the lint_on_request_only opt-out" grep -qF 'lint_on_request_only' "$H/rules/autonomy.md"
check "CLAUDE.md documents rules/project/" grep -qF 'rules/project/' "$H/CLAUDE.md"
check "CLAUDE.md documents paths: frontmatter" grep -qF 'paths:' "$H/CLAUDE.md"
grep -qF 'not** auto-loaded' "$H/CLAUDE.md" "$HM" && fail "CLAUDE.md or harness-maintenance.md still claims rules are not auto-loaded (measured false 2026-10-19)" || ok "CLAUDE.md and harness-maintenance.md no longer claim rules aren't auto-loaded"
if pack_on node-ts; then   # ES, ESR: the node-ts pack's optional helper for ESLint projects (2026-10-19), and its root
check "eslint-summary.cjs exists+executable" test -x "$ES"
check "eslint-summary.cjs syntax" node --check "$ES"
ET=$(mktemp -d)
cat > "$ET/r.json" <<JSON
[{"filePath":"$ESR/src/a.ts","errorCount":1,"warningCount":1,"messages":[
   {"ruleId":"no-unused-vars","severity":2,"message":"x unused","line":3,"column":5},
   {"ruleId":"semi","severity":1,"message":"Missing semicolon","line":4,"column":1}]},
 {"filePath":"$ESR/src/b.ts","errorCount":2,"warningCount":0,"messages":[
   {"ruleId":"no-unused-vars","severity":2,"message":"y unused","line":7,"column":2},
   {"ruleId":null,"severity":2,"fatal":true,"message":"Parsing error","line":1,"column":1}]}]
JSON
EOUT=$(node "$ES" "$ET/r.json" src/a.ts src/nope.ts 2>&1); ERC=$?
es() { printf '%s\n' "$EOUT" | grep -qxF -- "$2" && ok "eslint-summary: $1" || fail "eslint-summary: $1 (wanted: $2)"; }
[ "$ERC" -eq 0 ] && ok "eslint-summary: exit 0 on a report with errors" || fail "eslint-summary: exit $ERC on fixture"
es "totals"                   "TOTAL errors=3 warnings=1 files=2 files_with_errors=2 fatal=1"
es "top rule first"           "RULE no-unused-vars errors=2 warnings=0"
es "parse errors named"       "RULE (parse error) errors=1 warnings=0"
es "error files by count"     "ERROR_FILE src/b.ts errors=2"
es "changed file counted"     "CHANGED src/a.ts errors=1 warnings=1"
es "changed error located"    "CHANGED_ERROR src/a.ts:3:5 no-unused-vars x unused"
es "unlinted changed path"    "CHANGED_NOT_LINTED src/nope.ts"
printf '%s\n' "$EOUT" | grep -q "^CHANGED src/b.ts" && fail "eslint-summary: unchanged b.ts reported as CHANGED" || ok "eslint-summary: unchanged file not CHANGED"
printf '%s\n' "$EOUT" | grep -q "^CHANGED_ERROR.*semi" && fail "eslint-summary: a warning listed as CHANGED_ERROR" || ok "eslint-summary: warnings stay out of CHANGED_ERROR"
node "$ES" >/dev/null 2>&1; [ $? -eq 64 ] && ok "eslint-summary: usage → 64" || fail "eslint-summary: usage exit"
echo '{not json' > "$ET/bad.json"; node "$ES" "$ET/bad.json" >/dev/null 2>&1; [ $? -eq 65 ] && ok "eslint-summary: bad report → 65" || fail "eslint-summary: bad-report exit"
MC=$(sed -n '/^function real(/,/^}/p; /^function matchesChanged/,/^}/p' "$ES" 2>/dev/null)   # matchesChanged calls real()
if [ -n "$MC" ] && node -e '
  const fs=require("fs"), path=require("path"); const ROOT=process.argv[1]; '"$MC"'
  const t=[["src/a.ts","./src/a.ts",true],["src/c/x.ts","src/c/",true],["src/ab.ts","src/a",false],["src/a.ts",".",false],["src/a.ts","../other/src/a.ts",false]];
  process.exit(t.every(([r,a,e])=>matchesChanged(r,a)===e)?0:1)' "$ROOT" 2>/dev/null
then ok "eslint-summary: matchesChanged edge cases (./, dir/, boundary, root, outside)"
else fail "eslint-summary: matchesChanged edge cases"; fi
node -e 'const fs=require("fs"),[f,root]=process.argv.slice(1);fs.writeFileSync(f,JSON.stringify([{filePath:root+"/src/c.ts",errorCount:25,warningCount:0,messages:Array.from({length:25},(_,i)=>({ruleId:"r",severity:2,message:"m"+i,line:i+1,column:1}))}]))' "$ET/cap.json" "$ESR"
COUT=$(node "$ES" "$ET/cap.json" src/c.ts $(for i in $(seq 1 25); do printf 'x%s.md ' "$i"; done) 2>&1)
[ "$(printf '%s\n' "$COUT" | grep -c '^CHANGED_ERROR src/c.ts')" = 20 ] && ok "eslint-summary: CHANGED_ERROR capped at 20 per file" || fail "eslint-summary: CHANGED_ERROR not capped at 20"
printf '%s\n' "$COUT" | grep -qxF 'CHANGED_ERROR_MORE src/c.ts 5' && ok "eslint-summary: CHANGED_ERROR_MORE line" || fail "eslint-summary: no CHANGED_ERROR_MORE src/c.ts 5"
[ "$(printf '%s\n' "$COUT" | grep -c '^CHANGED_NOT_LINTED ')" = 20 ] && printf '%s\n' "$COUT" | grep -qxF 'CHANGED_NOT_LINTED_MORE 5' && ok "eslint-summary: CHANGED_NOT_LINTED capped at 20 + _MORE" || fail "eslint-summary: CHANGED_NOT_LINTED not capped"
rm -rf "$ET"
else
  pskip "eslint-summary.cjs: exists, syntax, summary lines, exits, matchesChanged, caps" node-ts
fi

if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]; then   # the harness source repo only: never an adopter's own install.sh (2026-10-19)
  IT=$(mktemp -d); git -C "$IT" init -q
  bash "$ROOT/install.sh" "$IT" >/dev/null 2>&1
  sed -n 3p "$IT/.claude/.harness-manifest" 2>/dev/null | grep -qE '^source (~/|/)' && ok "install: manifest line 3 records 'source <path>'" || fail "install: manifest has no 'source' line 3"
  sc() { CLAUDE_PROJECT_DIR="$IT" bash "$IT/.claude/hooks/session-context.sh" 2>/dev/null; }
  sc | grep -q 'harness_edited=0' && ok "session-context: clean install → harness_edited=0" || fail "session-context: no harness_edited=0 on a clean install"
  sc | grep -qE 'harness_source=(~/|/)' && ok "session-context: prints harness_source" || fail "session-context: no harness_source"
  echo '<!-- local edit -->' >> "$IT/.claude/rules/git.md"
  sc | grep -q 'harness_edited=1' && ok "session-context: one edited file → harness_edited=1" || fail "session-context: edit not counted"
  mv "$IT/.claude/.harness-manifest" "$IT/m.bak"; OUT=$(sc); RC=$?
  { [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q '^\[harness\]' && ! printf '%s' "$OUT" | grep -q 'harness_edited'; } \
    && ok "session-context: no manifest → line printed, no drift fields, exit 0" || fail "session-context: no-manifest case"
  mv "$IT/m.bak" "$IT/.claude/.harness-manifest"; rm -f "$IT/.claude/rules/bug-fixes.md"; OUT=$(sc); RC=$?
  { [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'harness_edited=1'; } \
    && ok "session-context: deleted installed file → exit 0, not counted as edited" || fail "session-context: deleted-file case"
  IT2=$(mktemp -d); git -C "$IT2" init -q; bash "$ROOT/install.sh" "$IT2" >/dev/null 2>&1
  grep -v '^source ' "$IT2/.claude/.harness-manifest" > "$IT2/m" && mv "$IT2/m" "$IT2/.claude/.harness-manifest"   # legacy 2-line header
  FIRST=$(grep -vE '^(#|version |source |packs( |$))' "$IT2/.claude/.harness-manifest" | head -1 | awk '{print $2}')
  echo '<!-- edit -->' >> "$IT2/.claude/$FIRST"
  DOC=$(bash "$ROOT/install.sh" --doctor "$IT2" 2>&1)
  printf '%s' "$DOC" | grep -qF "edited locally: $FIRST" && ok "install --doctor: legacy manifest's FIRST entry is still checked" || fail "install --doctor skipped the first entry of a legacy manifest ($FIRST)"
  { printf '%s' "$DOC" | grep -q 'manifest: all installed files match' && ! printf '%s' "$DOC" | grep -q 'missing: /'; } \
    || true   # (the edit above makes "all match" false by design; the FIRST-entry check is the real one)
  IT3=$(mktemp -d); git -C "$IT3" init -q; bash "$ROOT/install.sh" "$IT3" >/dev/null 2>&1
  printf '[gone](./zz-nope.md)\n' > "$IT3/.claude/rules/zz-old.md"; printf y > "$IT3/.claude/rules/zz-edited.md"   # a relative link that breaks once retired
  HX=$(printf '[gone](./zz-nope.md)\n' | sha256sum | cut -d' ' -f1)
  printf '%s  rules/zz-old.md\n%s  rules/zz-edited.md\n' "$HX" "$HX" >> "$IT3/.claude/.harness-manifest"
  UPD=$(bash "$ROOT/install.sh" --update "$IT3" 2>&1)
  { ls "$IT3"/.claude/.harness-retired/*/rules/zz-old.md >/dev/null 2>&1 && [ ! -e "$IT3/.claude/rules/zz-old.md" ]; } \
    && ok "install --update: retires an unedited file that left core" || fail "install --update: unedited orphan not retired"
  { [ -e "$IT3/.claude/rules/zz-edited.md" ] && printf '%s' "$UPD" | grep -qF 'edited locally, kept: rules/zz-edited.md'; } \
    && ok "install --update: keeps (and warns about) an edited file that left core" || fail "install --update: edited orphan not kept with a warning"
  grep -q 'rules/zz-old.md' "$IT3/.claude/.harness-manifest" && fail "install --update: retired orphan still in the manifest" || ok "install --update: retired orphan dropped from the manifest"
  grep -q 'rules/zz-edited.md' "$IT3/.claude/.harness-manifest" && ok "install --update: edited orphan stays tracked in the manifest" || fail "install --update: edited orphan dropped out of tracking"
  bash "$ROOT/install.sh" --doctor "$IT3" 2>&1 | grep -q 'left core.*rules/zz-edited.md' && ok "install --doctor keeps reporting the edited orphan" || fail "install --doctor no longer reports the edited orphan"
  (cd "$IT3" && CLAUDE_PROJECT_DIR="$IT3" bash "$IT3/.claude/scripts/harness-check.sh" 2>&1) | grep -q '\.harness-retired/' \
    && fail "installed harness-check scans .harness-retired/ (retired files' links are broken by design)" \
    || ok "installed harness-check ignores .harness-retired/"
  rm -rf "$IT3"
  printf '#!/bin/sh\ntouch "$(dirname "$0")/ADOPTER_INSTALL_RAN"\n' > "$IT/install.sh"
  (cd "$IT" && CLAUDE_PROJECT_DIR="$IT" bash "$IT/.claude/scripts/harness-check.sh" >/dev/null 2>&1)
  [ -e "$IT/ADOPTER_INSTALL_RAN" ] && fail "installed harness-check ran the adopter's own install.sh" || ok "installed harness-check never runs an adopter's install.sh"
  rm -rf "$IT" "$IT2"
fi

echo "== 5e. Loading classes: always / guides / paths (2026-10-21) =="
# Every rule loads in every session and subagent unless it says otherwise (measured 2026-10-19), so
# each rule declares its class: `load: always` (class 1) or `paths:` (class 3); class 2 lives in guides/.
fm() { awk 'NR==1&&/^---$/{f=1;next} f&&/^---$/{exit} f' "$1" 2>/dev/null; }
fm_has() { fm "$1" | grep -q "^$2:"; }
# Harness-owned agents. A project may keep its own agents in agents/ (claude-office, 2026-11-06); they are not
# held to the harness's agent contracts. Installed: the manifest's agents/ entries. Harness repo (no manifest): all.
owned_agents() { # owned_agents [<H>]
  local h="${1:-$H}" p
  if [ -f "$h/.harness-manifest" ]; then
    grep -vE '^(#|version |source )' "$h/.harness-manifest" | awk '{print $2}' | grep -E '^agents/[^/]+\.md$' | sort \
      | while IFS= read -r p; do [ -f "$h/$p" ] && echo "$h/$p"; done
  else ls "$h"/agents/*.md 2>/dev/null; fi
}
agent_name() { local n; n=$(fm "$1" | sed -n 's/^name:[[:space:]]*//p' | head -1 | sed "s/[[:space:]]*\$//; s/^[\"']//; s/[\"']\$//"); echo "${n:-$(basename "$1" .md)}"; }
name_clashes() { # name_clashes [<H>]: one line per project agent whose name: is also a harness agent's (which loads is undefined)
  local h="${1:-$H}" own f o n
  own=$(owned_agents "$h")
  for f in "$h"/agents/*.md; do
    [ -f "$f" ] || continue; printf '%s\n' "$own" | grep -qxF "$f" && continue
    n=$(agent_name "$f")
    while IFS= read -r o; do [ -n "$o" ] && [ "$(agent_name "$o")" = "$n" ] && echo "$(basename "$f") reuses the name '$n' of harness agent $(basename "$o")"; done <<< "$own"
  done
}
paths_of() { fm "$1" | awk '/^paths:/{p=1; sub(/^paths:[ ]*/,"");
    if($0 ~ /^\[/){gsub(/^\[|\][ ]*$/,""); n=split($0,a,","); for(i=1;i<=n;i++){g=a[i]; gsub(/^[ ]*"?|"?[ ]*$/,"",g); if(g!="") print g}; p=0; next}   # flow list
    if($0!=""){gsub(/^"|"$/,""); print}; next}
  p&&/^[ ]*- /{sub(/^[ ]*- [ ]*/,""); gsub(/^"|"$/,""); print; next} p&&/^[^ ]/{p=0}'; }
guide_consumers() { # guide_consumers <guide> [<H>]: the files that name it (an index row counts: its consumers read the index)
  # a whole file name only: review.md (the react pack's) must not match code-review.md (2026-12-02). A pack
  # guide by its path from packs/ on: two packs may ship a review.md, and each needs its own index row.
  local h="${2:-$H}" b; b=$(basename "$1")
  case "${1#"$h"/}" in guides/packs/*/*) b=${1#"$h"/guides/} ;; esac
  b=$(printf '%s' "$b" | sed 's/\./\\./g')
  grep -l -E "(^|[^[:alnum:]_-])$b" $(ls "$h"/agents/*.md "$h"/commands/*.md "$h"/skills/*/SKILL.md "$h/CLAUDE.md" "$h/rules/project/guides-index.md" "$h"/rules/packs/*/index.md 2>/dev/null) 2>/dev/null | grep -vxF "$1"
}
guide_lint() { # guide_lint <H>: a PASS/FAIL line per guide (has a consumer) and per project guide (listed in the index)
  local h="$1" g
  for g in $(find "$h/guides" -name '*.md' 2>/dev/null | sort); do
    [ -n "$(guide_consumers "$g" "$h")" ] && echo "  PASS  guide ${g#$h/} has a consumer" || echo "  FAIL  guide ${g#$h/} has no consumer (nothing would ever load it)"
  done
  for g in $(find "$h/guides/project" -name '*.md' 2>/dev/null | sort); do
    grep -qF "$(basename "$g")" "$h/rules/project/guides-index.md" 2>/dev/null && echo "  PASS  project guide $(basename "$g") is in guides-index.md" || echo "  FAIL  project guide $(basename "$g") missing from rules/project/guides-index.md"
  done
}
glob_matches() { # glob_matches <root> <glob>... — prints the number of files under <root> matching any glob (ignores node_modules/.next/.git/.claude)
  node -e '
    const fs=require("fs"),path=require("path"),[root,...globs]=process.argv.slice(1);
    const rx=g=>new RegExp("^"+g.replace(/[.+^$()|[\]\\]/g,"\\$&").replace(/\{([^}]*)\}/g,(_,a)=>"("+a.split(",").join("|")+")")
      .replace(/\*\*\//g,"\u0001").replace(/\*\*/g,"\u0002").replace(/\*/g,"[^/]*").replace(/\?/g,"[^/]")
      .replace(/\u0001/g,"(?:.*/)?").replace(/\u0002/g,".*")+"$");
    const res=globs.map(rx), skip=new Set(["node_modules",".next",".git",".claude"]); let n=0;
    (function walk(d,rel){ let es=[]; try{es=fs.readdirSync(d,{withFileTypes:true})}catch{return}
      for(const e of es){ if(skip.has(e.name)) continue; const r=rel?rel+"/"+e.name:e.name;
        if(e.isDirectory()) walk(path.join(d,e.name),r); else if(res.some(x=>x.test(r))) n++; } })(root,"");
    console.log(n)' "$@"
}
class_lint() { # class_lint <H>: prints a FAIL line per rule whose loading class is wrong
  local h="$1" f l p
  for f in $(find "$h/rules" -name '*.md' 2>/dev/null | sort); do
    l=$(fm "$f" | grep '^load:' | head -1); p=0; fm_has "$f" paths && p=1
    if [ -n "$l" ] && [ "$p" = 1 ]; then echo "  FAIL  ${f#$h/}: has both load: and paths: (paths: wins, so it would not always load)"
    elif [ -n "$l" ] && [ "$l" != "load: always" ]; then echo "  FAIL  ${f#$h/}: '$l' is not a class (only 'load: always')"
    elif [ -z "$l" ] && [ "$p" = 0 ]; then echo "  FAIL  ${f#$h/}: no class marker (load: always | paths:)"; fi
  done
  for f in rules/autonomy.md rules/git.md rules/multi-session.md rules/project/git-release-flow.md; do
    [ -f "$h/$f" ] || continue
    { fm "$h/$f" | grep -qx 'load: always' && ! fm_has "$h/$f" paths; } || echo "  FAIL  safety rule $f must be exactly 'load: always' with no paths: (it would stop loading in plain sessions)"
  done
}
stale_lint() { # stale_lint <H>: prints a FAIL line per reference to a guide by a path other than guides/ (links or prose)
  local h="$1" names
  names=$(find "$h/guides" -name '*.md' -exec basename {} .md \; 2>/dev/null | sort -u | paste -sd'|')
  [ -n "$names" ] || return 0
  grep -rnE "\b($names)\.md" "$h/agents" "$h/commands" "$h/templates" "$h/rules" "$h/skills" "$h/CLAUDE.md" "$h/project.md" 2>/dev/null \
    | grep -v 'guides/' | grep -vE '^[^:]+:[0-9]+:### From ' | sed "s|^$h/|  FAIL  stale guide path: |" | cut -c1-170
}
paths_lint() { # paths_lint <H> <root>: PASS/FAIL per path-scoped rule (SKIP for a pack's); globs are passed as an array, never shell-expanded
  local h="$1" root="$2" f n pk GLA
  for f in $(find "$h/rules" -name '*.md' 2>/dev/null | sort); do
    fm_has "$f" paths || continue
    mapfile -t GLA < <(paths_of "$f")
    [ "${#GLA[@]}" -gt 0 ] || { echo "  FAIL  ${f#$h/}: paths: has no globs"; continue; }
    n=$(glob_matches "$root" "${GLA[@]}")
    if [ "$n" -gt 0 ]; then echo "  PASS  ${f#$h/}: paths: match $n file(s)"; continue; fi
    case "${f#$h/}" in   # a pack rule matching nothing says the pack may not fit this repo: no "packs" key = every pack (Decision 7)
      rules/packs/*/*) pk=${f#$h/rules/packs/}; pk=${pk%%/*}; echo "  SKIP  ${f#$h/}: paths: match no file (pack $pk may not apply here: narrow \"packs\" in .claude/project.md)" ;;
      *) echo "  FAIL  ${f#$h/}: paths: match no file" ;;
    esac
  done
}
for f in rules/autonomy.md rules/git.md rules/multi-session.md; do [ -f "$H/$f" ] || fail "safety rule $f missing"; done
CL=$(class_lint "$H"); [ -z "$CL" ] && ok "every rule has exactly one valid class; safety rules are load: always only" || { FAILS=$((FAILS + $(printf '%s\n' "$CL" | grep -c FAIL))); printf '%s\n' "$CL"; }
ST=$(stale_lint "$H"); [ -z "$ST" ] && ok "no reference to any guide by a non-guides/ path (links or prose)" || { FAILS=$((FAILS + $(printf '%s\n' "$ST" | grep -c FAIL))); printf '%s\n' "$ST"; }
GL=$(guide_lint "$H"); [ -n "$GL" ] && printf '%s\n' "$GL"; FAILS=$((FAILS + $(printf '%s\n' "$GL" | grep -c '^  FAIL')))
for a in $(owned_agents); do
  grep -qF 'rules/project/guides-index.md' "$a" && ok "$(basename "$a") is told to read the project guide index" || fail "$(basename "$a") never points at rules/project/guides-index.md"
done
NC=$(name_clashes); [ -z "$NC" ] && ok "no project agent reuses a harness agent's name" || while IFS= read -r l; do fail "$l: rename one of them"; done <<< "$NC"
# fixture: a project agent beside harness agents — only the manifest's agents are owned; a name: clash is caught
FA=$(mktemp -d); mkdir -p "$FA/agents"
printf -- '---\nname: tester\n---\n' > "$FA/agents/tester.md"; printf -- '---\nname: coder\n---\n' > "$FA/agents/coder.md"
printf -- '---\nname: "tester"\n---\n' > "$FA/agents/4-tester.md"; printf -- '---\nname: web-dev\n---\n' > "$FA/agents/3-web-dev.md"
printf '# m\nversion x\nsource ~/h\n%s  agents/tester.md\n%s  agents/coder.md\n%s  rules/git.md\n' a b c > "$FA/.harness-manifest"
[ "$(owned_agents "$FA" | xargs -n1 basename | tr '\n' ' ')" = "coder.md tester.md " ] && ok "owned_agents fixture: manifest agents only, project agents left out" || fail "owned_agents fixture: got '$(owned_agents "$FA" | xargs -n1 basename | tr '\n' ' ')'"
FNC=$(name_clashes "$FA"); { [ "$(printf '%s\n' "$FNC" | grep -c .)" = 1 ] && printf '%s\n' "$FNC" | grep -q "^4-tester.md reuses the name 'tester'"; } && ok "name_clashes fixture: quoted name: clash caught, distinct project agent passes" || fail "name_clashes fixture: got '$FNC'"
rm "$FA/.harness-manifest"; [ "$(owned_agents "$FA" | grep -c .)" = 4 ] && [ -z "$(name_clashes "$FA")" ] && ok "owned_agents fixture: no manifest (harness repo) owns every agent" || fail "owned_agents fixture: no-manifest case"
rm -rf "$FA"
grep -qF 'rules/**/*.md' "$H/agents/reviewer.md" && ok "reviewer reads rules/** recursively (path-scoped and project rules too)" || fail "reviewer globs rules/ non-recursively (misses rules/project/)"
grep -qE 'Read.*guides/code-review\.md' "$H/agents/reviewer.md" && ok "reviewer Reads guides/code-review.md" || fail "reviewer only mentions guides/code-review.md, never Reads it"
# fixtures: the real lint functions, run against a fake tree, from a cwd where shell globbing would bite
FX=$(mktemp -d); mkdir -p "$FX/.claude/rules" "$FX/src/sub" "$FX/node_modules"; echo x > "$FX/src/sub/x.ts"; echo x > "$FX/node_modules/y.js"
printf -- '---\nload: always\npaths:\n  - "src/**"\n---\n' > "$FX/.claude/rules/both.md"
printf -- '---\nload: never\n---\n' > "$FX/.claude/rules/never.md"
printf -- '---\npaths:\n  - "src/**"\n---\n' > "$FX/.claude/rules/ok3.md"
printf -- '---\npaths: ["src/**", "lib/**"]\n---\n' > "$FX/.claude/rules/flow.md"   # flow-style YAML list
printf -- '---\npaths:\n  - "node_modules/**"\n---\n' > "$FX/.claude/rules/nm.md"
printf -- '---\nload: always\npaths:\n  - "src/**"\n---\n' > "$FX/.claude/rules/git.md"
FXC=$(class_lint "$FX/.claude")
[ "$(printf '%s\n' "$FXC" | grep -c FAIL)" = 4 ] && ok "class_lint fixture: both-keys, load: never, and safety-with-paths caught (4 FAILs)" || { fail "class_lint fixture: expected 4 FAILs"; printf '%s\n' "$FXC"; }
mkdir -p "$FX/.claude/rules/packs/zz"; printf -- '---\npaths:\n  - "**/*.zz"\n---\n' > "$FX/.claude/rules/packs/zz/p.md"   # a pack rule whose stack this repo lacks
FXP=$( cd "$FX" && paths_lint "$FX/.claude" "$FX" )
printf '%s\n' "$FXP" | grep -q 'ok3.md: paths: match 1 file' && ok "paths_lint from a cwd with src/ subdirs: globs not shell-expanded" || { fail "paths_lint expanded globs in the shell"; printf '%s\n' "$FXP"; }
printf '%s\n' "$FXP" | grep -q 'flow.md: paths: match 1 file' && ok "paths_lint parses a flow-style list (paths: [\"a\", \"b\"])" || fail "paths_lint can't parse a flow-style paths list"
printf '%s\n' "$FXP" | grep -q 'nm.md: paths: match no file' && ok "paths_lint: a node_modules-only glob fails" || fail "paths_lint counted node_modules"
{ printf '%s\n' "$FXP" | grep -qxF '  SKIP  rules/packs/zz/p.md: paths: match no file (pack zz may not apply here: narrow "packs" in .claude/project.md)' && ! printf '%s\n' "$FXP" | grep -q 'FAIL  rules/packs/zz/' && printf '%s\n' "$FXP" | grep -qxF '  FAIL  rules/nm.md: paths: match no file'; } \
  && ok "paths_lint: a pack rule that matches no file is a SKIP naming the pack and the remedy; a core rule still fails" || { fail "paths_lint: a pack rule that matches no file is not a SKIP naming the pack"; printf '%s\n' "$FXP"; }
mkdir -p "$FX/.claude/guides/project" "$FX/.claude/templates"; echo x > "$FX/.claude/guides/project/ext-sys.md"
echo 'see .claude/rules/ext-sys.md' > "$FX/.claude/templates/t.md"; echo '### From `rules/ext-sys.md` (provenance)' > "$FX/.claude/rules/prov.md"
FXS=$(stale_lint "$FX/.claude")
{ printf '%s\n' "$FXS" | grep -q 'templates/t.md' && ! printf '%s\n' "$FXS" | grep -q 'prov.md'; } && ok "stale_lint fixture: project guide name caught in a template; provenance header exempt" || { fail "stale_lint fixture"; printf '%s\n' "$FXS"; }
rm -rf "$FX"
GT=$(mktemp -d); mkdir -p "$GT/src"; echo x > "$GT/src/a.ts"
[ "$(glob_matches "$GT" '**/*.{ts,py}')" = 1 ] && ok "paths: match lint: brace glob positive control" || fail "paths: match lint brace glob broken"
rm -rf "$GT"
if [ "$H" != "$ROOT/core" ]; then   # installed projects only: globs must match real files
  PL=$(paths_lint "$H" "$ROOT"); printf '%s\n' "$PL"; FAILS=$((FAILS + $(printf '%s\n' "$PL" | grep -c FAIL)))
fi

echo "== 5f. Adversarial review (2026-10-22) =="
AR="$H/guides/adversarial-review.md"; HUNTER="$H/agents/adversarial-reviewer.md"
check "guides/adversarial-review.md exists" test -f "$AR"
for hd in "## Playbook" "## Finding discipline" "## Debate rules" "## Message shapes" "## Procedure" "## Case file" "## Tool boundaries"; do
  grep -qxF "$hd" "$AR" 2>/dev/null && ok "adversarial-review.md has '$hd'" || fail "adversarial-review.md lacks '$hd'"
done
for tok in AGREED WITHDRAWN REFUTED ESCALATED STALEMATE CONTESTED peer_added_evidence new_evidence NO_DIFF review_iter "tree:"; do
  grep -qF -- "$tok" "$AR" 2>/dev/null && ok "adversarial-review.md mentions $tok" || fail "adversarial-review.md never mentions $tok"
done
[ "$(tools_of "$HUNTER")" = "Read, Grep, Glob, Bash" ] && ok "adversarial-reviewer tools are exactly Read, Grep, Glob, Bash" || fail "adversarial-reviewer tools are not exactly 'Read, Grep, Glob, Bash'"
[ "$(model_of "$HUNTER")" = "claude-opus-5-5" ] && ok "adversarial-reviewer model claude-opus-5-5" || fail "adversarial-reviewer model is not claude-opus-5-5"
grep -qE 'Read.*guides/adversarial-review\.md' "$HUNTER" 2>/dev/null && ok "adversarial-reviewer Reads guides/adversarial-review.md" || fail "adversarial-reviewer never Reads guides/adversarial-review.md"
{ grep -qF 'hunter-A' "$HUNTER" && grep -qF 'hunter-B' "$HUNTER"; } 2>/dev/null && ok "adversarial-reviewer knows both roles hunter-A / hunter-B" || fail "adversarial-reviewer lacks hunter-A / hunter-B"
grep -qF '## Review Checklist' "$HUNTER" 2>/dev/null && fail "adversarial-reviewer still carries the ECC '## Review Checklist' stub section" || ok "adversarial-reviewer dropped the ECC checklist section"

JUDGE="$H/agents/review-judge.md"
check "agents/review-judge.md exists" test -f "$JUDGE"
[ "$(tools_of "$JUDGE")" = "Read, Grep, Glob, Bash" ] && ok "review-judge tools are exactly Read, Grep, Glob, Bash" || fail "review-judge tools are not exactly 'Read, Grep, Glob, Bash'"
[ "$(model_of "$JUDGE")" = "claude-opus-5-5" ] && ok "review-judge model claude-opus-5-5" || fail "review-judge model is not claude-opus-5-5"
grep -qE 'Read.*guides/adversarial-review\.md' "$JUDGE" 2>/dev/null && ok "review-judge Reads guides/adversarial-review.md" || fail "review-judge never Reads guides/adversarial-review.md"
for tok in UPHELD REFUTED OUTSIDE_REPO "question:"; do
  grep -qF -- "$tok" "$JUDGE" 2>/dev/null && ok "review-judge mentions $tok" || fail "review-judge never mentions $tok"
done
for a in adversarial-reviewer review-judge; do
  f="$H/agents/$a.md"; [ -f "$f" ] || continue
  for t in Edit Write NotebookEdit Agent; do
    has_tool "$f" "$t" && fail "$a lists $t (hunters and judge are read-only and never dispatch)" || ok "$a does not list $t"
  done
done

CODER="$H/agents/coder.md"
for tok in "FIX FROM ADVERSARIAL REVIEW" "not_applicable" "never fall back to the newest spec"; do
  grep -qF -- "$tok" "$CODER" && ok "coder.md knows findings-only mode: '$tok'" || fail "coder.md lacks '$tok' (findings-only mode)"
done
grep -qF -- '--fix-from-adversarial-review' "$H/commands/coder.md" && ok "commands/coder.md has --fix-from-adversarial-review" || fail "commands/coder.md lacks --fix-from-adversarial-review"

CMD="$H/commands/adversarial-review.md"
check "commands/adversarial-review.md exists" test -f "$CMD"
for tok in 'subagent_type: "adversarial-reviewer"' 'subagent_type: "review-judge"' 'subagent_type: "coder"' '--resume' '--no-fix' '--auto' '--max-iter' NO_DIFF STALLED NEEDS_OWNER SendMessage ToolSearch 'by id' 'Recompute `tree`' 'restart the current round' AskUserQuestion; do
  grep -qF -- "$tok" "$CMD" 2>/dev/null && ok "adversarial-review command mentions $tok" || fail "adversarial-review command never mentions $tok"
done
grep -qE 'Read.*guides/adversarial-review\.md' "$CMD" 2>/dev/null && ok "adversarial-review command Reads the guide" || fail "adversarial-review command never Reads guides/adversarial-review.md"
grep -qE '^1\. \*\*Hunt' "$CMD" 2>/dev/null && fail "adversarial-review command duplicates the round procedure (belongs in the guide)" || ok "adversarial-review command holds no round procedure of its own"

grep -qF 'adversarial-review.md' "$H/CLAUDE.md" && ok "CLAUDE.md indexes guides/adversarial-review.md" || fail "CLAUDE.md does not index adversarial-review.md"
grep -qF 'review-judge' "$H/CLAUDE.md" && ok "CLAUDE.md lists review-judge" || fail "CLAUDE.md does not list review-judge"
grep -qF 'adversarial-review.md' "$WF" && ok "ai-workflow.md points at adversarial-review.md" || fail "ai-workflow.md never mentions adversarial-review.md"
grep -qE 'Read.*guides/adversarial-review\.md' "$H/agents/reviewer.md" && ok "reviewer Reads guides/adversarial-review.md § Finding discipline" || fail "reviewer never Reads guides/adversarial-review.md"

# live-run defects, 2026-10-22 smoke test: untracked files in the tree hash; plugin stores leak earlier rounds; VALID semantics
grep -qF 'untracked' "$AR" && ok "adversarial-review.md tree hash covers untracked files" || fail "adversarial-review.md tree hash ignores untracked files (resume would miss a fix to a new file)"
grep -qF 'untracked' "$CMD" 2>/dev/null && ok "adversarial-review command recomputes tree over untracked files too" || fail "adversarial-review command recomputes tree without untracked files"
for a in adversarial-reviewer review-judge; do
  grep -qF '.remember/' "$H/agents/$a.md" 2>/dev/null && ok "$a never reads .remember/ (plugin store leaks earlier rounds)" || fail "$a may grep .remember/ and see earlier rounds' findings"
done
grep -qF '.remember/' "$AR" && ok "adversarial-review.md names .remember/ among paths agents never read" || fail "adversarial-review.md does not exclude .remember/"
grep -qF 'is `AGREED` at once' "$AR" && ok "adversarial-review.md: VALID at the asserter's severity is AGREED at once" || fail "adversarial-review.md leaves cross-examination VALID → AGREED unspecified"

# resume drill, 2026-10-22: the tree hash must not cover .claude/; escalations carry over; scratchpad folders per round
grep -qF 'tree` never covers `.claude/' "$AR" && ok "adversarial-review.md tree hash excludes .claude/" || fail "adversarial-review.md tree hash covers .claude/ (every case-file write looks like a tree change)"
grep -qF 'carry over' "$AR" && ok "adversarial-review.md: unanswered ESCALATED/STALEMATE items carry over across rounds" || fail "adversarial-review.md does not say escalations carry over"
grep -qF 'own subfolder' "$AR" && ok "adversarial-review.md: each round's agents get their own scratchpad subfolder" || fail "adversarial-review.md does not isolate scratchpad folders per round"

# final review fix pass, 2026-10-22: execution points an orchestrator had to guess
grep -qF 'second `CHALLENGE`' "$AR" && ok "adversarial-review.md: judge ladder ends on the challenger's second CHALLENGE, no content check" || fail "adversarial-review.md: judge-ladder termination needs a content judgement"
grep -qF 'both sides are exhausted, or the cap' "$AR" && ok "adversarial-review.md: a finding stalemates when both sides are exhausted or the cap" || fail "adversarial-review.md: exhaustion (one side or both) is ambiguous"
grep -qF 'same_as' "$AR" && ok "adversarial-review.md: duplicate findings merge via same_as" || fail "adversarial-review.md has no rule for duplicate findings"
grep -qF 'one block per phase' "$AR" && ok "adversarial-review.md: a reply may carry one block per phase asked" || fail "adversarial-review.md: added findings cannot be ruled on in a turn reply"
grep -qF '`CLARIFY` carrying the re-graded severity' "$AR" && ok "adversarial-review.md: the asserter accepts a re-grade with CLARIFY" || fail "adversarial-review.md tells the asserter to ACCEPT (a challenger response)"
grep -qF 'before the breaker' "$AR" && ok "adversarial-review.md: Coder rejections are judged before the breaker" || fail "adversarial-review.md: the breaker punishes Coder for correct rejections"
grep -qF 'relays only the blocks' "$AR" && ok "adversarial-review.md: the orchestrator relays blocks, not prose" || fail "adversarial-review.md relays unbounded prose"
for a in adversarial-reviewer review-judge; do grep -qF '20 lines' "$H/agents/$a.md" && ok "$a bounds its prose" || fail "$a has no prose bound"; done
grep -qF 'estimated cost' "$CMD" && ok "adversarial-review command prints an estimated cost before dispatching" || fail "adversarial-review command never estimates cost"
grep -qF 'xargs -0 -r' "$H/scripts/review-tree.sh" && grep -qF 'show-toplevel' "$H/scripts/review-tree.sh" && ok "review-tree.sh runs from the repo root and skips sha256sum with no files" || fail "review-tree.sh hangs on stdin with no untracked files or depends on cwd"
grep -qF 'the base ref, the diff' "$AR" && ok "adversarial-review.md judge capsule carries the base ref" || fail "adversarial-review.md judge capsule lacks the base ref"
if [ "$H" = "$ROOT/core" ]; then   # harness repo only: the design doc is not installed
  grep -qF 'after the resume drill' "$ROOT/docs/2026-10-22-adversarial-review-design.md" && ok "design § Verified says which fixes landed after the resume drill" || fail "design § Verified misstates when the live-run fixes landed"
fi

# deferred minors from the final review and the live runs, 2026-10-22
grep -qF 'iteration: <review_iter>' "$AR" && ok "adversarial-review.md: the Coder message carries review_iter" || fail "adversarial-review.md: the Coder message lacks review_iter"
grep -qF 'project.md missing' "$AR" && ok "adversarial-review.md: hunt capsule allows a missing project.md" || fail "adversarial-review.md: hunt capsule assumes project.md"
grep -qF 'branch gate' "$CMD" && sed -n '/^## Resume/,/^## Final/p' "$CMD" | grep -qF 'branch gate' && ok "adversarial-review command: resume runs the branch gate when fixes are on" || fail "adversarial-review command: resume skips the branch gate"
grep -qF 'check-ignore' "$CMD" && ok "adversarial-review command warns when .claude/runs/ is not ignored" || fail "adversarial-review command never checks that .claude/runs/ is ignored"
grep -qF 'Gitignored with the other run logs' "$AR" && fail "adversarial-review.md still claims .claude/runs/ is gitignored" || ok "adversarial-review.md no longer claims .claude/runs/ is gitignored"
grep -qF 'SUPERSEDED' "$AR" && ok "adversarial-review.md: an abandoned round attempt's findings are SUPERSEDED" || fail "adversarial-review.md: abandoned round attempt unspecified"
for f in "$AR" "$HUNTER" "$JUDGE"; do grep -qF 'git check-ignore' "$f" && ok "$(basename "$f") whitelists git check-ignore" || fail "$(basename "$f") lacks git check-ignore in the read-only git list"; done
grep -qF 'only the field names' "$HUNTER" && ok "adversarial-reviewer uses only the guide's field names" || fail "adversarial-reviewer may invent field names"
grep -qF 'scratchpad' "$CODER" && ok "coder.md allows scratchpad probe scripts" || fail "coder.md cannot run a probe script to check its own fix"

sed -n 's/^description: //p' "$HUNTER" | head -1 | grep -qF '/adversarial-review' && ok "adversarial-reviewer description is scoped to /adversarial-review" || fail "adversarial-reviewer description invites auto-dispatch of a lone hunter"

# installer: .claude/runs/ must be ignored (the case file and the feature-flow run log live there)
if [ "$H" = "$ROOT/core" ]; then
  IT=$(mktemp -d); git -C "$IT" init -q; git -C "$IT" config core.excludesFile /dev/null; printf 'node_modules\n' > "$IT/.gitignore"   # the machine's own ignores out (§ 2g)
  bash "$ROOT/install.sh" "$IT" >/dev/null 2>&1
  grep -qxF '.claude/runs/' "$IT/.gitignore" && ok "install.sh adds .claude/runs/ to .gitignore" || fail "install.sh does not add .claude/runs/ to .gitignore"
  sed -i '/^\.claude\/runs\/$/d' "$IT/.gitignore"; bash "$ROOT/install.sh" --update "$IT" >/dev/null 2>&1
  grep -qxF '.claude/runs/' "$IT/.gitignore" && ok "install.sh --update restores the .claude/runs/ ignore" || fail "install.sh --update does not restore the .claude/runs/ ignore"
  bash "$ROOT/install.sh" --update "$IT" >/dev/null 2>&1; [ "$(grep -cxF '.claude/runs/' "$IT/.gitignore")" = 1 ] && ok "install.sh never duplicates the ignore line" || fail "install.sh duplicated the ignore line"
  rm -rf "$IT"
fi
# verify-quote: SSRF hardening (2026-10-22) — https or data only; no loopback, private, link-local or unspecified targets; redirects re-checked
VQ="$H/scripts/verify-quote.sh"
vq() { # vq <expected-exit> <label> <url> <reason-regex>
  local out; out=$(bash "$VQ" "$3" "hello" 2>/dev/null); local got=$?
  if [ "$got" -eq "$1" ] && printf '%s' "$out" | grep -qiE "$4"; then ok "[verify-quote] $2 → $out"; else fail "[verify-quote] $2 → exit $got '$out' (expected $1 /$4/)"; fi
}
vq 2 "http scheme refused"      "http://example.com/"                      "scheme"
vq 2 "loopback literal refused" "https://127.0.0.1/"                       "private|loopback"
vq 2 "localhost refused"        "https://localhost/"                       "private|loopback"
# literal addresses are built with printf so the leak check's IPv4 pattern never sees one in source
vq 2 "link-local refused"       "https://$(printf '%d.%d.%d.%d' 169 254 169 254)/latest/meta-data" "private|link-local"
vq 2 "RFC1918 refused"          "https://$(printf '%d.%d.%d.%d' 10 0 0 1)/"     "private"
vq 2 "v4-mapped v6 (hex) refused"    "https://[::ffff:7f00:1]/"            "private|embeds"
vq 2 "v4-mapped v6 (dotted) refused" "https://[::ffff:$(printf '%d.%d.%d.%d' 127 0 0 1)]/" "private|embeds"
vq 2 "NAT64 refused"                 "https://[64:ff9b::7f00:1]/"          "private|embeds"
vq 2 "6to4 refused"                  "https://[2002:7f00:1::1]/"           "private|embeds"
vq 2 "IPv4-compatible v6 refused"    "https://[::7f00:1]/"                 "private|embeds"
vq 2 "IPv6 loopback refused"    "https://[::1]/"                           "private|loopback"
vq 2 "unspecified refused"      "https://0.0.0.0/"                         "private|unspecified"
vq 0 "data: positive control"   "data:text/html,$(printf 'a%.0s' $(seq 1 250)) hello world" "MATCH"

# readiness Task 1: hunters list what they set aside; the others rule on it. Section-scoped pins
# (one line per section, whitespace squeezed) on the sentences that carry the behaviour.
ar_sec() { sed -n "/$1/,/$2/p" "$3" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g'; }
grep -qE 'set_aside: \[\].*\{file, line, what, why\}' "$AR" && ok "adversarial-review.md: hunt reply carries set_aside: [] {file, line, what, why}" || fail "adversarial-review.md: hunt reply lacks set_aside: [] {file, line, what, why}"
grep -qE 'set_aside_rulings: \[\].*\{hunter, index, ruling: AGREE \| PROMOTE, severity, reason\}' "$AR" && ok "adversarial-review.md: cross-examination reply carries set_aside_rulings with AGREE | PROMOTE" || fail "adversarial-review.md: cross-examination reply lacks set_aside_rulings with AGREE | PROMOTE"
FDS=$(ar_sec '^## Finding discipline' '^## Debate rules' "$AR")
for tok in 'An input an outside party can craft (a URL, a header, a payload) is a trigger.' 'hypothetical edge cases with no trigger are the primary failure mode'; do
  printf '%s\n' "$FDS" | grep -qF -- "$tok" && ok "adversarial-review.md § Finding discipline: '$tok'" || fail "adversarial-review.md § Finding discipline lacks '$tok'"
done
SAS=$(ar_sec '^### What you set aside' '^### False positives to skip' "$AR")
for tok in 'suspected defect in behaviour' 'Items the false-positive list names as style or preference are not set-aside entries: do not list them.' \
           'a `reason` that cites file:line and names the trigger' 'Hypothetical edge cases with no trigger are still not findings: do not `PROMOTE` one.' \
           'A `PROMOTE` makes the entry a finding of the round, one finding however many hunters promote it' 'its asserter is the lowest-letter promoter' \
           "its id continuing that promoter's own sequence" "to be stated in the asserter's first turn" 'no further `RULINGS` request' \
           'the hunter that set it aside counts as ruling `FALSE_POSITIVE` with its `why`' 'every `AGREE` counts as `FALSE_POSITIVE` with its `reason`' \
           'every other `PROMOTE` counts as `VALID` at its severity' 'These rulings count as written' 'existing debate rules apply in the same round' \
           'does not count as a new finding for a dry round'; do
  printf '%s\n' "$SAS" | grep -qF -- "$tok" && ok "adversarial-review.md § What you set aside: '$tok'" || fail "adversarial-review.md § What you set aside lacks '$tok'"
done
ar_sec '^### A round' '^### The loop' "$AR" | grep -qF 'becomes one finding of this round' \
  && ok "adversarial-review.md § A round step 2 names the promotion" || fail "adversarial-review.md § A round step 2 never names the promotion"
ar_sec '^### Cross-examination message' '^### Cross-examination reply' "$AR" | grep -qF '`set_aside` list' \
  && ok "adversarial-review.md: the cross-examination message carries the others' set_aside lists" || fail "adversarial-review.md: cross-examination message does not carry the others' set_aside lists"
TMS=$(ar_sec '^### Turn message' '^### Turn reply' "$AR")
for tok in "the set-aside entry is relayed as its author's ruling" "as that hunter's ruling"; do
  printf '%s\n' "$TMS" | grep -qF -- "$tok" && ok "adversarial-review.md § Turn message relays a promoted finding: '$tok'" || fail "adversarial-review.md § Turn message lacks '$tok'"
done
CVS=$(ar_sec '^### Critique variants' '^## Procedure' "$AR")
for tok in 'minus `questions[]`, `probed` and `set_aside`' 'carrying no set-aside lists' 'minus `set_aside_rulings`'; do
  printf '%s\n' "$CVS" | grep -qF -- "$tok" && ok "adversarial-review.md § Critique variants: critics carry no set-aside fields ('$tok')" || fail "adversarial-review.md § Critique variants lacks '$tok'"
done
HPS=$(ar_sec '^## Input' '^## What you do NOT do' "$HUNTER")
for tok in 'set_aside_rulings' 'every suspected defect' 'PROMOTE' 'cites file:line' 'its designated challenger follows guide § Debate rules (at `N = 2`, its author)' 'findings and their `set_aside` lists, grouped by hunter'; do
  printf '%s\n' "$HPS" | grep -qF -- "$tok" && ok "adversarial-reviewer mentions $tok" || fail "adversarial-reviewer never mentions $tok"
done
printf '%s\n' "$HPS" | grep -qF 'its author is its designated challenger' \
  && fail "adversarial-reviewer still makes a set-aside entry's author its designated challenger at any N" || ok "adversarial-reviewer: the designated challenger of a promoted entry follows § Debate rules"

echo "== 5g. Team flow (2026-10-22) =="
# ai-workflow.md is the lead's contract: § Team protocol subsections and § Procedure; the peers' part
# (§ Message shapes, § Questions) moved to team-contract.md (2026-12-08); new tokens
for hd in "## Team protocol" "### Roster and run document" "### Blockers and decisions" "### Councils" "### Bounds" "### Resume" "## Procedure"; do
  grep -qxF "$hd" "$WF" && ok "ai-workflow.md has '$hd'" || fail "ai-workflow.md lacks '$hd'"
done
for hd in "## Message shapes" "## Questions"; do
  grep -qxF "$hd" "$TC" && ok "team-contract.md has '$hd'" || fail "team-contract.md lacks '$hd'"
done
for tok in QUESTION ANSWER OBJECTION POSITION DECISION decisions_applied gate_iter "--max-gate-iter" "by: lead | council | owner | assumed" NEEDS_OWNER "cannot be settled by the lead" '`main` only' "cost line" "standby brief"; do
  [ "$tok" = "--" ] && continue
  grep -qF -- "$tok" "$WF" && ok "ai-workflow.md mentions $tok" || fail "ai-workflow.md never mentions $tok"
done
for tok in questions_asked "then resumes the asker" "when the asker next goes idle"; do
  grep -qF -- "$tok" "$TC" && ok "team-contract.md mentions $tok" || fail "team-contract.md never mentions $tok"
done

# peers: § Team sections, SendMessage boundary, contract pairs
for a in coder tester reviewer planner; do
  for hd in "### When you ask" "### When you are asked" "### When a decision arrives" "### When you object"; do
    grep -qxF "$hd" "$H/agents/$a.md" && ok "$a has '$hd'" || fail "$a lacks '$hd'"
  done
  grep -qF 'Without the team'"'"'s roles (or a run-document path) in your brief, this section does not apply' "$H/agents/$a.md" && ok "$a: no-team rule (the roles in the brief, wave 4)" || fail "$a lacks the no-team rule (the roles in the brief, wave 4)"
  grep -qF 'Without a roster' "$H/agents/$a.md" && fail "$a still keys its team section on a roster the lead never sends (wave 4)" || ok "$a: no roster-keyed rule (wave 4)"
done
for f in $(owned_agents); do
  a=$(basename "$f" .md)
  case " coder tester reviewer planner research-lead incident-investigator " in
    *" $a "*) has_tool "$f" SendMessage && ok "$a lists SendMessage" || fail "$a should list SendMessage";;
    *) has_tool "$f" SendMessage && fail "$a lists SendMessage (only the four peers and the two research agents may)" || ok "$a does not list SendMessage";;
  esac
done
pair "decisions_applied" coder.md
pair "QUESTION" coder.md
pair "is_decision" tester.md
pair "OBJECTION" tester.md
pair "POSITION" planner.md
pair "rationale" reviewer.md

# hunters' routed question
grep -qF 'at most one per finding, routed to Coder' "$AR" && ok "adversarial-review.md hunt reply carries questions[] (one per finding, routed to Coder)" || fail "adversarial-review.md hunt reply lacks questions[]"
grep -qF 'citing `D<n>`' "$AR" && ok "adversarial-review.md: an answer citing D<n> withdraws the finding" || fail "adversarial-review.md lacks the D<n> withdrawal rule"
grep -qF 'questions[]' "$HUNTER" && ok "adversarial-reviewer knows the routed question (questions[])" || fail "adversarial-reviewer lacks the routed question (questions[])"

# the command: locus and arguments only; the switchboard rule; resume re-dispatches
FF="$H/commands/feature-flow.md"
grep -qE 'Read.*ai-workflow\.md' "$FF" && ok "feature-flow Reads ai-workflow.md" || fail "feature-flow never Reads ai-workflow.md"
for tok in '--max-gate-iter' '--resume' switchboard 'by agent id' 'every id is dead' AskUserQuestion 'adversarial-review.md' 'agent: lead' gate_iter 'cost line' NEEDS_OWNER STALLED; do
  grep -qF -- "$tok" "$FF" && ok "feature-flow mentions $tok" || fail "feature-flow never mentions $tok"
done
for hd in '### Step 3 — Coder' '### Step 4 — Tester'; do
  grep -qF "$hd" "$FF" && fail "feature-flow still holds the procedure ('$hd'); it belongs in ai-workflow.md § Procedure" || ok "feature-flow holds no '$hd' step"
done
# readiness Task 4: § Procedure gains a Readiness step between Gate and Finish; its lead-side rules live
# in that step (one home), the command points there
PRS=$(sed -n '/^## Procedure/,/^## Bug mode/p' "$WF" | grep -nE '^[0-9]+\. \*\*(Gate|Readiness|Finish)\.\*\*' | sed 's/:\([0-9]*\)\. \*\*\([A-Za-z]*\).*/ \1 \2/' | paste -sd';')
[ "$(printf '%s' "$PRS" | sed 's/^[0-9]* //;s/;[0-9]* /;/g')" = "6 Gate;7 Readiness;8 Finish" ] \
  && ok "ai-workflow.md § Procedure: 6 Gate, 7 Readiness, 8 Finish, in that order" || fail "ai-workflow.md § Procedure steps are '$PRS', want 6 Gate, 7 Readiness, 8 Finish in order"
RDS=$(sed -n '/^7\. \*\*Readiness\.\*\*/,/^8\. \*\*Finish/p' "$WF" | sed '$d' | tr '\n' ' ' | sed 's/  */ /g')
for tok in 'step: readiness' 'mode: flow' 'may_dispatch' '`dispatched`' 'FIX FROM READINESS' 'readiness_file' 'fixed: [' \
           'one gate round' 'Starting it does not increment `gate_iter`' 'touched only tests and docs raises no `delta` finding' \
           'one hunt round over the delta' 'exits at once and writes its `## Final`' 'no dry-check round' '`dry_streak` stays as the gate'"'"'s exit left it' \
           'A Tester `BUGS_FOUND` there is handled as step 4'"'"'s loop' 'at `test_iter`'"'"'s cap the step ends' \
           'in the same write as the state block'"'"'s `round`' 'record the ids sent as `readiness.fixed`' 'its `changed_files` as `readiness.changed_files`' \
           'no dry-check round for dryness' 'the uncovered-delta probe of § The loop step 2 still applies' 'cannot exit `APPROVED` while a delta file is uncovered' \
           'Either way, an exit other than `APPROVED`' 'step 8 with the gate'"'"'s status and the open findings' \
           '`round_kind: fix`' '`tree` rewrite' 'adds the `R` ids it covers to `readiness.fixed`' 'each gate fix'"'"'s `changed_files` to `readiness.changed_files`' \
           '`readiness.tester_since_fix: no`' \
           'readiness.max_iter' 'usual status' 'open findings' 'block_reason' 'guides/readiness.md' \
           'wait for its block' \
           '§ The loop step 5 does' 'take the snapshot `r<N+1>`' '`## Superseded final (r<N>)`' 'until the round'"'"'s exit writes a new `## Final`' \
           'rises by one at this dispatch' 'minus the previous block'"'"'s' 'as the gate counts them' \
           'A round that changed nothing' 'each open finding listed with its reason' 'A Coder `BLOCKED` ends the step' \
           'resume Tester' 'of every gate fix in 2 together' 'readiness.rounds++'; do
  printf '%s' "$RDS" | grep -qF -- "$tok" && ok "ai-workflow.md § Procedure step 7 (Readiness): '$tok'" || fail "ai-workflow.md § Procedure step 7 (Readiness) lacks '$tok'"
done
# fix round 1: the delta round takes the gate's own snapshot and delta (I1); the count rises by increments (I3);
# the flow cannot have REVIEWED (M1)
# fix round 2: the heading is superseded before the snapshot is taken (C); a delta round adds no gate_iter (E)
RDSUP=$(printf '%s' "$RDS" | grep -bo 'Superseded final' | head -1 | cut -d: -f1); RDSNP=$(printf '%s' "$RDS" | grep -bo 'take the snapshot' | head -1 | cut -d: -f1)
{ [ -n "$RDSUP" ] && [ -n "$RDSNP" ] && [ "$RDSUP" -lt "$RDSNP" ]; } && ok "ai-workflow.md step 7.2 supersedes ## Final before it takes the snapshot" || fail "ai-workflow.md step 7.2 takes the snapshot before superseding ## Final (or names neither)"
for tok in 'plus the code files Coder just changed' 'its count before this step' '`REVIEWED`' 'gate_iter++'; do
  printf '%s' "$RDS" | grep -qF -- "$tok" && fail "ai-workflow.md § Procedure step 7 still says '$tok'" || ok "ai-workflow.md § Procedure step 7 no longer says '$tok'"
done
printf '%s\n' "$(sed -n '/^state:/,/^```/p' "$WF")" | grep -qF '  readiness: {agent: <id>, readiness_file: <path>, rounds: <n>, fixed: [<ids>], changed_files: [<paths>], tester_since_fix: yes | no}' \
  && ok "state block records the readiness agent, file, fix rounds, ids sent, changed files and the Tester re-run (M5, D, O)" || fail "state block lacks '  readiness: {agent: <id>, readiness_file: <path>, rounds: <n>, fixed: [<ids>], changed_files: [<paths>], tester_since_fix: yes | no}'"
RSM=$(sed -n '/^### Resume/,/^## Procedure/p' "$WF" | tr '\n' ' ' | sed 's/  */ /g')
for tok in 'At `step: readiness`' 'without `## Final`' 'adversarial-review.md) § Resume' 'the recorded `readiness_file`, `fixed` and `changed_files`' '`rounds` counts on' 'Tester first when `tester_since_fix` is `no`'; do
  printf '%s' "$RSM" | grep -qF -- "$tok" && ok "ai-workflow.md § Resume at step: readiness: '$tok'" || fail "ai-workflow.md § Resume at step: readiness lacks '$tok'"
done
sed -n '/^8\. \*\*Finish/,/^## Bug mode/p' "$WF" | tr '\n' ' ' | grep -qF 'readiness note' \
  && ok "ai-workflow.md § Procedure step 8 (Finish): the recap carries the readiness note" || fail "ai-workflow.md § Procedure step 8 (Finish): the recap lacks the readiness note"
for tok in 'subagent_type: "readiness"' 'FIX FROM READINESS' '§ Procedure step 7' '§ Procedure step 8'; do
  grep -qF -- "$tok" "$FF" && ok "feature-flow mentions $tok" || fail "feature-flow never mentions $tok"
done
FFR=$(sed -n '/^- \*\*Readiness:\*\*/,/^- \*\*Report/p' "$FF" | tr '\n' ' ')
{ printf '%s' "$FFR" | grep -qF 'run_in_background: false' && printf '%s' "$FFR" | grep -qF 'wait for its reply'; } \
  && ok "feature-flow: readiness is dispatched in the foreground and waited for (M6)" || fail "feature-flow: the readiness dispatch is not foreground with a wait for its reply"
if [ "$H" = "$ROOT/core" ]; then
  sed -n '/^### 5\. Where it runs/,/^### 6\./p' "$ROOT/docs/2026-12-10-readiness-design.md" | tr '\n' ' ' | grep -qF 'only after a gate that exits `APPROVED`' \
    && ok "readiness design § 5 records that the step runs only after an approved gate" || fail "readiness design § 5 does not record that the step runs only after an approved gate"
  RDD5=$(sed -n '/^### 5\. Where it runs/,/^### 6\./p' "$ROOT/docs/2026-12-10-readiness-design.md" | tr '\n' ' ' | sed 's/  */ /g')
  { printf '%s' "$RDD5" | grep -qF 'bounded by `readiness.max_iter`' && printf '%s' "$RDD5" | grep -qF 'its fixes count against `gate_iter`' && ! printf '%s' "$RDD5" | grep -qF 'counted against `gate_iter`'; } \
    && ok "readiness design § 5: a delta round is bounded by readiness.max_iter, its fixes count against gate_iter" || fail "readiness design § 5 still counts the delta round against gate_iter"
  for tok in 'within the same cap' 'a delta round would not fit the gate cap'; do
    printf '%s' "$RDD5" | grep -qF -- "$tok" && fail "readiness design § 5 still says '$tok' (a delta round is bounded by readiness.max_iter)" || ok "readiness design § 5 no longer says '$tok'"
  done
fi
grep -qF 'readiness.max_iter' "$FF" && fail "feature-flow restates the readiness loop (its rules live in ai-workflow.md § Procedure step 7)" || ok "feature-flow points at the readiness loop, restates none of it"

grep -qF 'Team flow' "$H/CLAUDE.md" && ok "CLAUDE.md names the team flow" || fail "CLAUDE.md still calls it a feature workflow pipeline"
grep -qF 'switchboard' "$H/CLAUDE.md" && ok "CLAUDE.md says the lead is the switchboard" || fail "CLAUDE.md does not mention the switchboard"

# final-review fix pass (2026-10-23)
grep -qF 'recorded before the hunt was dispatched' "$AR" && grep -qF 'recorded before the hunt was dispatched' "$WF" && ok "only a decision recorded before the hunt withdraws a finding (both guides)" || fail "a lead can mint a decision inside the gate and withdraw a finding"
grep -qF 'fresh status block; the step does not advance' "$TC" && ok "team-contract.md: a delivered ANSWER yields a fresh status block before the step advances" || fail "team-contract.md: non-blocking reconcile has no completion"
grep -qF 'first option is taken as its `POSITION`' "$TC" && ok "team-contract.md: a busy asker's first option stands as its POSITION" || fail "team-contract.md: council on a busy peer's question unspecified"
grep -qF 'case file'"'"'s `review_iter` is `gate_iter`' "$WF" && ok "ai-workflow.md maps gate_iter to the case file's review_iter" || fail "ai-workflow.md never maps gate_iter to the case file"
grep -qF 'in a team run, a blocking `QUESTION`' "$CODER" && ok "coder.md: a contradictory spec is a blocking QUESTION in a team run" || fail "coder.md still says BLOCKED for a contradictory spec in every run"
for a in reviewer tester; do grep -qF 'blocking: yes' "$H/agents/$a.md" && ok "$a: its per-finding question is blocking" || fail "$a: per-finding question blocking-ness unspecified"; done
grep -qF 'several `QUESTION` blocks in one reply' "$TC" && ok "team-contract.md: several questions per pause reply" || fail "team-contract.md allows only one QUESTION per reply"
grep -qF 'The roster lives in the state block only' "$WF" && ok "ai-workflow.md: no roster broadcast (peers address main only)" || fail "ai-workflow.md still broadcasts a roster nobody uses"
grep -qF 'send the roster to all' "$FF" && fail "feature-flow still broadcasts the roster" || ok "feature-flow holds no roster broadcast"
grep -qF '`assumed` decision is treated as `council`' "$WF" && ok "ai-workflow.md: objection to an assumed decision has a route" || fail "ai-workflow.md: objection to an assumed decision has no route"
for a in coder tester reviewer planner; do grep -qF 'A reply that is only an `ANSWER`, a `POSITION`' "$H/agents/$a.md" && ok "$a: standby replies carry no status block" || fail "$a: standby replies would carry a bogus status block"; done
grep -qF 'unless `--no-test`' "$WF" && ok "ai-workflow.md: Tester after a gate fix respects --no-test" || fail "ai-workflow.md: Tester after a gate fix ignores --no-test"
grep -qE 're-dispatch Coder' "$WF" && fail "ai-workflow.md § Iteration policy still says re-dispatch Coder" || ok "ai-workflow.md routing says resume, not re-dispatch"
grep -qF 'into one dispatch' "$FF" && ok "feature-flow: never collapse into one dispatch (wording restored)" || fail "feature-flow: 'collapse into one' contradicts the one-message team-up"
grep -qF 'quoting the spec line' "$WF" && ok "ai-workflow.md: move 1 must quote the spec line" || fail "ai-workflow.md: move 1 has no criterion"
grep -qF 'context is at risk' "$WF" && ok "ai-workflow.md: the lead stops with the resume command when its context is at risk" || fail "ai-workflow.md: no lead-context ceiling rule"
for a in coder tester reviewer planner; do for tok in is_decision applies_to question_id; do grep -qF "$tok" "$H/agents/$a.md" && ok "$a mentions $tok" || fail "$a never mentions $tok (shape not pinned)"; done; done
if [ "$H" = "$ROOT/core" ]; then grep -qF 'minted' "$ROOT/docs/2026-10-22-team-flow-design.md" && ok "team-flow design records the minted-decision incident" || fail "team-flow design lacks the minted-decision incident"; fi

# readiness Task 3: a resume takes the newest run document whose first fenced block is keyed state:; a
# readiness file (keyed readiness:) is never one, however new. The guide's own selection line runs here.
RSL=$(sed -n '/^### Resume/,/^## Procedure/p' "$WF" | grep -m1 '^ls -t \.claude/runs/\*\.md')
RSX=$(mktemp -d); mkdir -p "$RSX/.claude/runs"
rsdoc() { printf '# %s\n\n```yaml\n%s:\n  mode: %s\n```\n' "$2" "$3" "$4" > "$RSX/.claude/runs/$1"; touch -d "$5" "$RSX/.claude/runs/$1"; }
rspick() { [ -n "$RSL" ] && (cd "$RSX" && bash -c "$RSL" 2>/dev/null </dev/null); }
rsdoc 2026-12-09-feat-x.md run state feature '2 hours ago'; rsdoc 2026-12-10-readiness-feat-x.md readiness readiness standalone 'now'
[ "$(rspick)" = .claude/runs/2026-12-09-feat-x.md ] && ok "--resume: with a newer readiness file, the guide's selection line takes the older run document" || fail "--resume selection line '${RSL:-<not found in ai-workflow.md § Resume>}' took '$(rspick)', want .claude/runs/2026-12-09-feat-x.md"
rsdoc 2026-12-10-feat-y.md run state feature '1 hour ago'
[ "$(rspick)" = .claude/runs/2026-12-10-feat-y.md ] && ok "--resume selection line: positive control, the newest run document wins over an older one" || fail "--resume selection line took '$(rspick)', want .claude/runs/2026-12-10-feat-y.md (the newest run document)"
# final review (I7): a case file is keyed state: too, and during a gate round it is the newest file; the
# selection line leaves case files out, so a bare --resume still reaches the run document
rsdoc 2026-12-10-adversarial-feat-y.md case state fix '10 minutes ago'
[ "$(rspick)" = .claude/runs/2026-12-10-feat-y.md ] && ok "--resume selection line: a newer case file (keyed state: too) is not taken; the run document is" || fail "--resume selection line took '$(rspick)' with a newer case file, want .claude/runs/2026-12-10-feat-y.md"
# the same for /adversarial-review --resume: a newer readiness file whose slug contains "adversarial" is not taken
RSA=$(sed -n '/^### Resume/,/^## Case file/p' "$AR" | grep -m1 '^ls -t \.claude/runs/\*-adversarial-\*\.md')
rsapick() { [ -n "$RSA" ] && (cd "$RSX" && bash -c "$RSA" 2>/dev/null </dev/null); }
rm -f "$RSX"/.claude/runs/*
rsdoc 2026-12-09-adversarial-fix-x.md case state fix '2 hours ago'; rsdoc 2026-12-10-readiness-fix-adversarial-x.md readiness readiness standalone 'now'
[ "$(rsapick)" = .claude/runs/2026-12-09-adversarial-fix-x.md ] && ok "/adversarial-review --resume: a newer readiness file with 'adversarial' in its slug is not taken; the case file is" || fail "/adversarial-review --resume selection line '${RSA:-<not found in adversarial-review.md § Resume>}' took '$(rsapick)', want .claude/runs/2026-12-09-adversarial-fix-x.md"
rsdoc 2026-12-10-adversarial-fix-y.md case state fix '1 hour ago'
[ "$(rsapick)" = .claude/runs/2026-12-10-adversarial-fix-y.md ] && ok "/adversarial-review --resume selection line: positive control, the newest case file wins" || fail "/adversarial-review --resume selection line took '$(rsapick)', want .claude/runs/2026-12-10-adversarial-fix-y.md"
rm -rf "$RSX"
for c in "$FF" "$H/commands/fix-bug.md" "$H/commands/adversarial-review.md"; do
  sed -n '/^## Resume/,/^## /p' "$c" 2>/dev/null | tr '\n' ' ' | grep -qF 'keyed `readiness:`' && ok "$(basename "$c") § Resume: a readiness file (keyed readiness:) is never a run" || fail "$(basename "$c") § Resume never says a readiness file (keyed \`readiness:\`) is not a run"
done
for g in "$WF" "$AR"; do
  sed -n '/^### Resume/,/^##/p' "$g" 2>/dev/null | sed '1d' | tr '\n' ' ' | grep -qF 'keyed `readiness:`' && ok "$(basename "$g") § Resume: a readiness file (keyed readiness:) is never a run" || fail "$(basename "$g") § Resume never says a readiness file (keyed \`readiness:\`) is not a run"
done
RDS=$(sed -n '/^7\. \*\*Readiness\.\*\*/,/^8\. \*\*Finish/p' "$WF" | sed '$d' | tr '\n' ' ' | sed 's/  */ /g')
RSM=$(sed -n '/^### Resume/,/^## Procedure/p' "$WF" | tr '\n' ' ' | sed 's/  */ /g')
for c in "$FF" "$H/commands/fix-bug.md"; do
  sed -n '/^## Resume/,/^## /p' "$c" 2>/dev/null | tr '\n' ' ' | grep -qF 'nor a case file' && ok "$(basename "$c") § Resume: nor a case file is a run" || fail "$(basename "$c") § Resume never says a case file is not a run"
done
printf '%s' "$RSM" | grep -qF 'nor a case file' && ok "ai-workflow.md § Resume: nor a case file is a run" || fail "ai-workflow.md § Resume never says a case file is not a run"
# final review (M3): the flow state a resume needs is written when it happens
for tok in 'or by a gate fix in 2' 'under `--no-test` it stays `yes`' 'first write in this round adds the `R` ids it covers to `readiness.fixed`' 'when Coder replies'; do
  printf '%s' "$RDS" | grep -qF -- "$tok" && ok "ai-workflow.md § Procedure step 7 (M3): '$tok'" || fail "ai-workflow.md § Procedure step 7 (M3) lacks '$tok'"
done
printf '%s' "$RSM" | grep -qF 'Coder never replied' && ok "ai-workflow.md § Resume: fixed ids without changed_files mean Coder never replied (M3)" || fail "ai-workflow.md § Resume: no rule for fixed ids without changed_files (M3)"

echo "== 5h. Thoroughness knobs (2026-10-27) =="
# guides/thoroughness.md is the single home of the knob table, presets, shared flags and angles;
# commands and agents point at it by section and never repeat a number.
TH="$H/guides/thoroughness.md"
check "guides/thoroughness.md exists" test -f "$TH"
for hd in "## Knob table" "## Width semantics" "## Presets" "## Input" "## Angles" "## Delta and probed" "## Agent ceiling" "## Counting"; do
  grep -qxF "$hd" "$TH" 2>/dev/null && ok "thoroughness.md has '$hd'" || fail "thoroughness.md lacks '$hd'"
done
KT=$(sed -n '/^## Knob table$/,/^## /p' "$TH" 2>/dev/null)
trim_cell() { awk -F'|' -v c="$1" 'NR==1{v=$c; gsub(/^[ \t]+|[ \t]+$/,"",v); print v; exit}'; }
for f in $(owned_agents); do
  a=$(basename "$f" .md); row=$(printf '%s\n' "$KT" | grep -E '^\| `'"$a"'`')
  n=$(printf '%s\n' "$KT" | grep -cE '^\| `'"$a"'`')
  [ "$n" = 1 ] && ok "knob table has exactly one row for $a" || { fail "knob table has $n rows for $a (wants exactly 1)"; continue; }
  w="$(printf '%s\n' "$row" | trim_cell 3) $(printf '%s\n' "$row" | trim_cell 4) $(printf '%s\n' "$row" | trim_cell 5)"
  r=$(printf '%s\n' "$row" | trim_cell 6)
  { printf '%s\n' "$w" | grep -qxE '[1-8] [1-8] [1-8]' || { [ -n "$r" ] && [ "$r" != "—" ]; }; } \
    && ok "knob row $a is a width (1–8) or carries a reason" || fail "knob row $a is neither a width 1–8 nor a reason"
done
for a in research-lead incident-investigator repro-driver designer coder tester reviewer planner review-judge research-judge runner internal-reader; do
  row=$(printf '%s\n' "$KT" | grep -E '^\| `'"$a"'`'); r=$(printf '%s\n' "$row" | trim_cell 6)
  [ -n "$r" ] && [ "$r" != "—" ] && ok "singleton $a carries its reason" || fail "singleton $a has no reason in the knob table"
  ws=0; for c in 3 4 5; do printf '%s\n' "$row" | trim_cell $c | grep -qxE '1|n/a|one per dispute' && ws=$((ws + 1)); done
  [ "$ws" = 3 ] && ok "singleton $a never widens (1, n/a or one per dispute)" || fail "singleton $a has a width other than 1 / n/a / one per dispute"
done
for pr in '| hunters / critics per round | 2 | 2 | 3 | 5 |' '| `--max-agents` default | 12 | 24 | 48 | 64 |'; do
  grep -qxF -- "$pr" "$TH" 2>/dev/null && ok "thoroughness.md preset row: $pr" || fail "thoroughness.md preset row missing or wrong: $pr"
done
grep -F -- '--effort=quick' "$TH" 2>/dev/null | grep -qF '"max_agents": 48' \
  && ok "thoroughness.md: --effort=quick beats project.md \"max_agents\": 48 (one line)" || fail "thoroughness.md lacks the --effort=quick vs \"max_agents\": 48 example on one line"
# final-review fixes, commit 1: one home per contract
grep -qF 'in the scratchpad' "$TH" 2>/dev/null && fail "thoroughness.md § Delta keeps snapshots 'in the scratchpad' (they live under .claude/runs/)" || ok "thoroughness.md § Delta: snapshots are not in the scratchpad"
grep -qF 'passes the whole ceiling' "$TH" 2>/dev/null && fail "thoroughness.md still says /research passes the whole ceiling to the lead" || ok "thoroughness.md: /research no longer passes the whole ceiling"
grep -qF 'round_kind: probe' "$TH" 2>/dev/null && ok "thoroughness.md: a probe round is not a dry-check round" || fail "thoroughness.md lacks 'round_kind: probe' in § Dry rounds"
grep -qF 'run so far' "$TH" 2>/dev/null && fail "thoroughness.md still defines dry_rounds as 'run so far'" || ok "thoroughness.md defines dry_rounds as dispatched"
grep -qF 'by itself' "$TH" 2>/dev/null && fail "thoroughness.md still says the ceiling never changes the status 'by itself'" || ok "thoroughness.md: the ceiling's PARTIAL is unconditional"
grep -qF 'rm -rf "$OUT/files"' "$H/scripts/review-tree.sh" 2>/dev/null && ok "review-tree.sh snapshot replaces an older one (rm -rf \"\$OUT/files\")" || fail "review-tree.sh snapshot lacks rm -rf \"\$OUT/files\""
sed -n '/^### Resume/,/^## Case file/p' "$AR" 2>/dev/null | grep -qF 'retake' \
  && ok "adversarial-review.md § Resume retakes the snapshot when tree differs" || fail "adversarial-review.md § Resume lacks 'retake'"
sed -n '/^### Resume/,/^## Case file/p' "$AR" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g' | grep -qF "abandoned attempt's \`hunters:\` to \`dispatched\`" \
  && ok "adversarial-review.md § Resume counts the abandoned hunters" || fail "adversarial-review.md § Resume does not add the abandoned hunters to dispatched"
sed -n '/^## Case file/,/^## Tool/p' "$AR" 2>/dev/null | grep -qF 'round:' \
  && ok "adversarial-review.md state block has round:" || fail "adversarial-review.md state block lacks round:"
grep -qF 'unless your capsule names another angle' "$HUNTER" 2>/dev/null \
  && ok "adversarial-reviewer: a capsule may name another angle (dry rounds rotate)" || fail "adversarial-reviewer: angle assignment ignores the dry-round rotation"
# final-review fixes, commit 2: pin the remaining preset rows; knob table agrees with presets
for pr in '| `K` (dry rounds) | 0 | 0 | 1 | 3 |' '| gatherer width (searcher, web-reader, writer) | 1 | 1 | 2 | 3 |' \
          '| adversarial cap: `--max-iter` in `/adversarial-review` | 1 | 3 | 5 | 8 |' \
          '| adversarial cap: `--max-gate-iter` in `/feature-flow` | 1 | 2 | 3 | 5 |'; do
  grep -qxF -- "$pr" "$TH" 2>/dev/null && ok "thoroughness.md preset row: $pr" || fail "thoroughness.md preset row missing or wrong: $pr"
done
PT=$(sed -n '/^## Presets$/,/^## Agent ceiling$/p' "$TH" 2>/dev/null)
cells3() { awk -F'|' -v s="$1" '{for(i=s;i<s+3;i++){v=$i; gsub(/^[ \t]+|[ \t]+$/,"",v); printf "%s%s", v, (i<s+2?" ":"\n")}; exit}'; }  # first of 3 columns
hrow=$(printf '%s\n' "$PT" | grep -F '| hunters / critics per round |' | cells3 4)
grow=$(printf '%s\n' "$PT" | grep -F '| gatherer width (searcher, web-reader, writer) |' | cells3 4)
for pair in "adversarial-reviewer:$hrow" "searcher:$grow" "web-reader:$grow" "writer:$grow"; do
  a=${pair%%:*}; want=${pair#*:}
  got=$(printf '%s\n' "$KT" | grep -E '^\| `'"$a"'`' | cells3 3)
  [ -n "$want" ] && [ "$got" = "$want" ] && ok "knob table $a ($got) matches the preset table" || fail "knob table $a ('$got') differs from the preset table ('$want')"
done
sed -n '/^### Roster and run document/,/^### Peer messages/p' "$WF" 2>/dev/null | grep -qF 'knobs:' \
  && ok "ai-workflow.md run-document state block has knobs:" || fail "ai-workflow.md run-document state block lacks knobs:"
grep -qF 'never re-resolved' "$WF" 2>/dev/null && ok "ai-workflow.md § Resume keeps knobs, never re-resolved" || fail "ai-workflow.md lacks 'never re-resolved'"
grep -qF 'floored to that width with a warning' "$TH" 2>/dev/null && ok "thoroughness.md § Input floors --max-agents to the width" || fail "thoroughness.md § Input lacks the --max-agents floor"
for tok in quick standard thorough exhaustive --effort --width --dry --max-agents 8 warn cycle hunter-H time-and-config claims-and-consumers probed "tried:" "reason: agent ceiling" "cut at its cap" "counts once toward" "git ls-files --others" "--effort=quick" '"max_agents": 48' '"width": {"searcher": 2}'; do
  grep -qF -- "$tok" "$TH" 2>/dev/null && ok "thoroughness.md mentions $tok" || fail "thoroughness.md never mentions $tok"
done
grep -qF 'A round of parallel briefs to one teammate type counts once toward `--max-iter`; the width is the number of agents in that round.' "$TH" 2>/dev/null \
  && ok "thoroughness.md § Counting holds the counting sentence verbatim" || fail "thoroughness.md lacks the counting sentence verbatim"
sed -n '/^## Delta and probed$/,/^## /p' "$TH" 2>/dev/null | grep -qF 'git ls-files --others' \
  && ok "thoroughness.md § Delta counts untracked files (git ls-files --others)" || fail "thoroughness.md § Delta ignores untracked files"
grep -qF 'thoroughness.md' "$H/CLAUDE.md" && ok "CLAUDE.md § Guides lists thoroughness.md" || fail "CLAUDE.md § Guides does not list thoroughness.md"

# adversarial review rewired to the knobs (task 2): four angles, N-way tally, delta, dry-check rounds
for tok in time-and-config claims-and-consumers hunter-H probed "designated challenger" "no majority" "dry-check round" dry_rounds "knobs:" 2K "cut at its cap" "survives its cross-examination" "reason: agent ceiling" "thoroughness.md § Angles" "Here are the other hunters' findings, grouped by hunter" "Name what you probed in"; do
  grep -qF -- "$tok" "$AR" 2>/dev/null && ok "adversarial-review.md mentions $tok" || fail "adversarial-review.md never mentions $tok"
done
grep -qF 'A round of parallel briefs to one teammate type counts once toward `--max-iter`; the width is the number of agents in that round.' "$AR" 2>/dev/null \
  && ok "adversarial-review.md holds the counting sentence verbatim (counts once toward)" || fail "adversarial-review.md lacks the counting sentence verbatim"
sed -n '/^### Hunt capsule/,/^### Hunt reply/p' "$AR" 2>/dev/null | grep -qF delta \
  && ok "adversarial-review.md hunt capsule carries the delta" || fail "adversarial-review.md hunt capsule has no delta"
sed -n '/^### Hunt reply/,/^### Cross-examination message/p' "$AR" 2>/dev/null | grep -qF 'probed:' \
  && ok "adversarial-review.md hunt reply has probed" || fail "adversarial-review.md hunt reply lacks probed"
sed -n '/^## Case file/,/^## Tool boundaries/p' "$AR" 2>/dev/null | grep -qF 'knobs:' \
  && ok "adversarial-review.md state block has knobs:" || fail "adversarial-review.md state block lacks knobs:"
sed -n '/^## Case file/,/^## Tool boundaries/p' "$AR" 2>/dev/null | grep -qF 'dry_rounds:' \
  && ok "adversarial-review.md state block has dry_rounds:" || fail "adversarial-review.md state block lacks dry_rounds:"
sed -n '/^### The loop/,/^### Report/p' "$AR" 2>/dev/null | grep -qF 'git ls-files --others' \
  && ok "adversarial-review.md § The loop computes the delta over untracked files" || fail "adversarial-review.md § The loop delta ignores untracked files"
grep -qE 'Dispatch (two|2) `adversarial-reviewer`' "$AR" 2>/dev/null \
  && fail "adversarial-review.md still dispatches a fixed two hunters (fixed width)" || ok "adversarial-review.md dispatches the resolved hunter width"
NWAY=$(sed -n '/^- \*\*N-way cross-examination/,/^- \*\*Burden of proof/p' "$AR" 2>/dev/null)
for tok in lowest same_as "no majority \`VALID\` or \`FALSE_POSITIVE\`"; do
  printf '%s\n' "$NWAY" | grep -qF -- "$tok" && ok "adversarial-review.md N-way bullet: $tok" || fail "adversarial-review.md N-way bullet lacks $tok"
done
printf '%s\n' "$NWAY" | grep -qF 'CONTESTED` for a `minor' \
  && fail "adversarial-review.md N-way bullet: no majority on a minor/nit skips the asserter's turn" || ok "adversarial-review.md N-way bullet: no majority on a minor/nit gets the asserter's turn"
LOOP=$(sed -n '/^### The loop/,/^### Report/p' "$AR" 2>/dev/null)
for tok in 'never increment `review_iter`' '`--no-fix` keeps them' 'nobody probed' '.claude/runs/' '*Coder could not act* trips regardless'; do
  printf '%s\n' "$LOOP" | grep -qF -- "$tok" && ok "adversarial-review.md § The loop: $tok" || fail "adversarial-review.md § The loop lacks: $tok"
done
sed -n '/^## Procedure/,/^### Before/p' "$AR" 2>/dev/null | grep -qF 'A round of parallel briefs to one teammate type counts once toward `--max-iter`; the width is the number of agents in that round.' \
  && ok "adversarial-review.md § Procedure opens with the counting sentence" || fail "adversarial-review.md § Procedure lacks the counting sentence"
for tok in 'dry_streak:' 'dispatched:' 'round_kind:'; do
  sed -n '/^## Case file/,/^## Tool boundaries/p' "$AR" 2>/dev/null | grep -qF -- "$tok" && ok "adversarial-review.md state block has $tok" || fail "adversarial-review.md state block lacks $tok"
done
sed -n '/^## Delta and probed$/,/^## /p' "$TH" 2>/dev/null | grep -qF 'nobody probed' \
  && ok "thoroughness.md § Delta: an uncovered delta file blocks APPROVED" || fail "thoroughness.md § Delta: no consequence for an uncovered delta file"
sed -n '/^Consumers:/,/^$/p' "$TH" 2>/dev/null | grep -qF 'adversarial-reviewer' && ok "thoroughness.md consumers list adversarial-reviewer" || fail "thoroughness.md consumers omit adversarial-reviewer"
grep -qF 'reads § Angles for its bucket order' "$TH" 2>/dev/null && ok "thoroughness.md: hunters and critics read § Angles" || fail "thoroughness.md forbids the hunter reading § Angles"
grep -F '[thoroughness.md]' "$H/CLAUDE.md" | grep -qF 'adversarial-reviewer' && ok "CLAUDE.md thoroughness row lists adversarial-reviewer" || fail "CLAUDE.md thoroughness row omits adversarial-reviewer"
for tok in time-and-config claims-and-consumers hunter-H probed cycle; do
  grep -qF -- "$tok" "$HUNTER" 2>/dev/null && ok "adversarial-reviewer mentions $tok" || fail "adversarial-reviewer never mentions $tok"
done

# contract follow-ups from the 2026-10-28 verification (knobs design § Verified)
printf '%s\n' "$LOOP" | grep -qF 'of the shorter `issue`' \
  && ok "adversarial-review.md § The loop: sameness names its denominator (the shorter issue)" || fail "adversarial-review.md § The loop: 60 % of which issue's words is unnamed"
sed -n '/^## Case file/,/^## Tool boundaries/p' "$AR" 2>/dev/null | grep -qF '`## Final`' \
  && ok "adversarial-review.md § Case file appends ## Final" || fail "adversarial-review.md § Case file never appends the final block (## Final)"
RES=$(sed -n '/^### Resume/,/^## Case file/p' "$AR" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
for tok in '`## Final`' 'report its status and stop' 'named explicitly'; do
  printf '%s\n' "$RES" | grep -qF -- "$tok" && ok "adversarial-review.md § Resume on a finished case file: $tok" || fail "adversarial-review.md § Resume on a finished case file lacks: $tok"
done
sed -n '/^## Resume/,/^## /p' "$H/commands/adversarial-review.md" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g' | grep -qF 'named explicitly' \
  && ok "commands/adversarial-review.md Resume stops on a finished case file unless named explicitly" || fail "commands/adversarial-review.md Resume re-runs a finished case file"
sed -n '/^## Debate rules/,/^### End states/p' "$AR" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g' | grep -qF 'carry the same pointers' \
  && ok "adversarial-review.md § Debate rules: both sides' turn messages carry the same pointers" || fail "adversarial-review.md § Debate rules lets one side get pointers the other does not"

# commands carry the shared flags (task 3); research.md joins the loop in task 4
FF="$H/commands/feature-flow.md"
for c in adversarial-review feature-flow fix-bug research; do
  hint=$(grep -m1 '^argument-hint:' "$H/commands/$c.md" 2>/dev/null)
  if printf '%s\n' "$hint" | grep -qE -- '--max-iter|--max-gate-iter'; then
    printf '%s\n' "$hint" | grep -qF -- '--effort' && ok "commands/$c.md argument-hint carries --effort" || fail "commands/$c.md argument-hint lacks --effort"
  fi
done
for c in adversarial-review feature-flow fix-bug; do
  for tok in 'guides/thoroughness.md' '--width' 'knobs:' 'dry-check'; do
    grep -qF -- "$tok" "$H/commands/$c.md" 2>/dev/null && ok "commands/$c.md mentions $tok" || fail "commands/$c.md never mentions $tok"
  done
done
grep -qF 'keeps dry-check' "$CMD" 2>/dev/null && ok "adversarial-review.md: --no-fix keeps dry-check rounds" || fail "adversarial-review.md: --no-fix does not say it keeps dry-check rounds"
grep -qE '^- `--max-gate-iter=N`.*preset' "$FF" 2>/dev/null && ok "feature-flow.md § Input: the preset sets --max-gate-iter" || fail "feature-flow.md § Input: --max-gate-iter does not name the preset"
grep -qF 'two `Agent` dispatches' "$CMD" 2>/dev/null && fail "adversarial-review.md still says two Agent dispatches (fixed width)" || ok "adversarial-review.md dispatches the resolved width"
tr '\n' ' ' < "$CMD" 2>/dev/null | sed 's/  */ /g' | grep -qF 'round N of ≤ M, W hunters, about $X' && ok "adversarial-review.md cost line matches the guide § Report" || fail "adversarial-review.md cost line differs from the guide § Report"
tr '\n' ' ' < "$WF" 2>/dev/null | sed 's/  */ /g' | grep -qF 'A round of parallel briefs to one teammate type counts once toward `--max-iter`; the width is the number of agents in that round.' \
  && ok "ai-workflow.md § Bounds holds the counting sentence" || fail "ai-workflow.md § Bounds lacks the counting sentence"
grep -qF 'knobs.width.adversarial-reviewer' "$CMD" 2>/dev/null && ok "adversarial-review.md dispatches knobs.width.adversarial-reviewer" || fail "adversarial-review.md never mentions knobs.width.adversarial-reviewer"
tr '\n' ' ' < "$WF" 2>/dev/null | sed 's/  */ /g' | grep -qiF 'team-flow widths are 1' && ok "ai-workflow.md § Bounds: team-flow widths are 1" || fail "ai-workflow.md § Bounds lacks 'team-flow widths are 1'"
grep -qF -- '--max-iter ignored, using 3' "$CMD" 2>/dev/null && fail "adversarial-review.md --max-iter fallback still hard-codes 3" || ok "adversarial-review.md --max-iter fallback names the preset cap"
grep -qE 'warn and use the default' "$H/commands/feature-flow.md" 2>/dev/null && ok "feature-flow.md caps fall back to the default" || fail "feature-flow.md caps lack the fallback"
grep -qE 'two hunters|both hunters' "$H/guides/ai-workflow.md" "$H/agents/review-judge.md" 2>/dev/null \
  && fail "ai-workflow.md / review-judge.md still say two/both hunters" || ok "ai-workflow.md / review-judge.md name no fixed hunter pair"

# research on the knobs (task 4): rounds count once, partitioned width, max_agents
RW="$H/guides/research-workflow.md"; RL="$H/agents/research-lead.md"; RC="$H/commands/research.md"
tr '\n' ' ' < "$RW" 2>/dev/null | sed 's/  */ /g' | grep -qF 'A round of parallel briefs to one teammate type counts once toward `--max-iter`; the width is the number of agents in that round.' && ok "research-workflow.md holds the counting sentence" || fail "research-workflow.md lacks the counting sentence"
grep -qF "dispatches 1 and 2 of the searcher's cap" "$RW" "$RL" "$TH" 2>/dev/null \
  && fail "a file still says dispatches 1 and 2 of the searcher's cap" || ok "no 'dispatches 1 and 2' wording left"
for tok in max_agents partition knobs; do
  grep -qF -- "$tok" "$RL" 2>/dev/null && ok "research-lead.md mentions $tok" || fail "research-lead.md never mentions $tok"
done
sed -n '/^1\. \*\*Set up/,/^2\. /p' "$RL" 2>/dev/null | grep -qF 'repro_agent_id' \
  && ok "research-lead.md § Set up counts repro_agent_id" || fail "research-lead.md § Set up lacks repro_agent_id in the counting paragraph"
grep -qF 'agent_id, status, round }' "$RL" 2>/dev/null && ok "research-lead.md dispatches[] carries round" || fail "research-lead.md dispatches[] lacks round"
grep -qF 'dispatches[]` (agent, status, round)' "$RW" 2>/dev/null && ok "research-workflow.md dispatches[] carries round" || fail "research-workflow.md dispatches[] lacks round"
grep -qF 'knobs.width' "$RW" 2>/dev/null && ok "research-workflow.md flow names knobs.width" || fail "research-workflow.md flow lacks knobs.width"
sed -n '/^- Thoroughness flags/,/^- `--resume/p' "$RC" 2>/dev/null | grep -qF 'guides/thoroughness.md' \
  && ok "commands/research.md thoroughness-flags bullet points at guides/thoroughness.md" || fail "commands/research.md thoroughness-flags bullet lacks guides/thoroughness.md"
for tok in 'knobs:' 'max_agents'; do
  sed -n '/^3\. \*\*Dispatch/,/^4\. /p' "$RC" 2>/dev/null | grep -qF -- "$tok" && ok "commands/research.md step 3 passes $tok" || fail "commands/research.md step 3 lacks $tok"
done
sed -n '/^3\. \*\*Dispatch/,/^4\. /p' "$RC" 2>/dev/null | grep -qF 'lead_agent_id: <id from the Agent result>' \
  && ok "commands/research.md lead.txt keeps the lead_agent_id line" || fail "commands/research.md lead.txt lost the lead_agent_id line"
sed -n '/^## Resume/,/^2\. /p' "$RC" 2>/dev/null | grep -qF 'max_agents:' \
  && ok "commands/research.md Resume reads knobs:/max_agents: from lead.txt" || fail "commands/research.md Resume never reads max_agents: from lead.txt"
grep -qF 'material Open row' "$RW" "$TH" 2>/dev/null && fail "cap and ceiling disagree: 'material Open row' still hedges PARTIAL" || ok "cap and ceiling both go PARTIAL unconditionally"
grep -qF "that teammate's counter after this round" "$RL" 2>/dev/null && ok "research-lead.md says what round holds" || fail "research-lead.md does not say what round holds"
for hint_tok in '--max-agents'; do
  grep -m1 '^argument-hint:' "$RC" 2>/dev/null | grep -qF -- "$hint_tok" && ok "commands/research.md argument-hint carries $hint_tok" || fail "commands/research.md argument-hint lacks $hint_tok"
done
U=$(grep -m1 '^argument-hint:' "$RC" 2>/dev/null | sed 's/^argument-hint: //; s/^"//; s/"$//')
grep -qF -- "Usage: /research $U" "$RC" 2>/dev/null && ok "commands/research.md usage line matches the argument-hint" || fail "commands/research.md usage line differs from the argument-hint"

# project.md carries the per-project override key (task 5); the parser reads it as is
if [ "$H" = "$ROOT/core" ]; then grep -qF '"thoroughness"' "$ROOT/project-template/project.md" && ok "project-template/project.md documents the thoroughness key" || fail "project-template/project.md lacks the thoroughness key"; fi
FX=$(mktemp -d); mkdir -p "$FX/.claude"
printf '# Project facts\n\n```json harness\n{\n  "thoroughness": {"preset": "thorough", "width": {"searcher": 2}}\n}\n```\n' > "$FX/.claude/project.md"
[ "$(CLAUDE_PROJECT_DIR="$FX" node "$H/hooks/lib/project-config.cjs" thoroughness.width.searcher 2>/dev/null)" = "2" ] && ok "project-config reads thoroughness.width.searcher" || fail "project-config does not read thoroughness.width.searcher"
[ "$(CLAUDE_PROJECT_DIR="$FX" node "$H/hooks/lib/project-config.cjs" thoroughness.preset 2>/dev/null)" = "thorough" ] && ok "project-config reads thoroughness.preset" || fail "project-config does not read thoroughness.preset"
[ -z "$(CLAUDE_PROJECT_DIR="$FX" node "$H/hooks/lib/project-config.cjs" thoroughness.max_agents 2>/dev/null)" ] && ok "project-config prints nothing for an absent thoroughness.max_agents" || fail "project-config prints something for an absent thoroughness key"
rm -rf "$FX"

echo "== 5i. Research critique (2026-10-27) =="
# The critique's procedure lives in research-workflow.md § Critique; its message shapes in
# adversarial-review.md § Message shapes › Critique variants; its record in the template.
RW="$H/guides/research-workflow.md"; AR="$H/guides/adversarial-review.md"
FT="$H/templates/findings-template.md"
grep -qxF '## Critique' "$RW" 2>/dev/null && ok "research-workflow.md has '## Critique'" || fail "research-workflow.md lacks '## Critique'"
RCQ=$(sed -n '/^## Critique$/,/^## Tool/p' "$RW" 2>/dev/null)
for hd in '### The round' '### Rebuttal' '### Dry loop' '### Closing the run' '### Case file' '### Standalone'; do
  printf '%s\n' "$RCQ" | grep -qxF -- "$hd" && ok "§ Critique has '$hd'" || fail "§ Critique lacks '$hd'"
done
for tok in 'FIXED' 'REBUTTAL' 'OUTSIDE_RUN' 'rebuttal: unavailable' 'critique.md' 'second main-session file' \
           '--critique'; do
  printf '%s\n' "$RCQ" | grep -qF -- "$tok" && ok "§ Critique mentions $tok" || fail "§ Critique never mentions $tok"
done
TH="$H/guides/thoroughness.md"
grep -qF 'critic width × (K + 1)' "$TH" 2>/dev/null && ok "thoroughness.md holds the reserve formula" || fail "thoroughness.md lacks the reserve formula"
sub() { printf '%s\n' "$RCQ" | sed -n "/^### $1\$/,/^##/{/^### $1\$/b;/^##/q;p;}"; } # one ### subsection's body
for tok in '1 + 2K' '60 %'; do
  sub 'Dry loop' | grep -qF -- "$tok" && ok "§ Critique › Dry loop mentions $tok" || fail "§ Critique › Dry loop never mentions $tok"
done
sub 'Standalone' | grep -qF 'never edits' && ok "§ Critique › Standalone says it never edits findings.md" || fail "§ Critique › Standalone lacks 'never edits'"
sub 'Case file' | grep -qF 'settled:' && ok "§ Critique › Case file state block has settled:" || fail "§ Critique › Case file lacks settled:"
grep -qxF '### Critique variants' "$AR" 2>/dev/null && ok "adversarial-review.md has '### Critique variants'" || fail "adversarial-review.md lacks '### Critique variants'"
ACV=$(sed -n '/^### Critique variants$/,/^## /p' "$AR" 2>/dev/null)
for tok in 'research-critic' 'critic-H' 'null-without-control' 'response: FIX | MAINTAIN | OUTSIDE_RUN' 'new_evidence' 're-check'; do
  printf '%s\n' "$ACV" | grep -qF -- "$tok" && ok "Critique variants mention $tok" || fail "Critique variants never mention $tok"
done
SB=$(sed -n '/^## Status blocks$/,/^## /p' "$RW" 2>/dev/null)
row=$(printf '%s\n' "$SB" | grep -E '^\| research-critic \|')
for tok in FINDINGS CLEAN RULINGS TURN; do
  printf '%s\n' "$row" | grep -qF -- "\`$tok\`" && ok "status row research-critic carries $tok" || fail "status row research-critic lacks $tok"
done
row=$(printf '%s\n' "$SB" | grep -E '^\| research-judge \|')
for tok in UPHELD REFUTED OUTSIDE_RUN; do
  printf '%s\n' "$row" | grep -qF -- "\`$tok\`" && ok "status row research-judge carries $tok" || fail "status row research-judge lacks $tok"
done
row=$(printf '%s\n' "$SB" | grep -E '^\| research-lead \|')
for tok in '`REBUTTAL`' '`critique`'; do
  printf '%s\n' "$row" | grep -qF -- "$tok" && ok "status row research-lead carries $tok" || fail "status row research-lead lacks $tok"
done
SW=$(sed -n '/^\*\*Single writer\.\*\*/,/^$/p' "$RW" 2>/dev/null)
for tok in 'critique.md' 'second main-session file'; do
  printf '%s\n' "$SW" | grep -qF -- "$tok" && ok "single-writer paragraph names $tok" || fail "single-writer paragraph never names $tok"
done
sed -n '/^## Flow and roles$/,/^\*\*Single writer/p' "$RW" 2>/dev/null | grep -qE '^ ├─ [0-9]+\. Critique' \
  && ok "flow diagram has a critique stage" || fail "flow diagram lacks a critique stage"
grep -qxF '## Critique' "$FT" 2>/dev/null && ok "findings-template.md has '## Critique'" || fail "findings-template.md lacks '## Critique'"
grep -qxF '## Claims checked' "$FT" 2>/dev/null && fail "findings-template.md still has '## Claims checked'" || ok "findings-template.md has no '## Claims checked'"
sed -n '/^## Critique$/,/^## /p' "$FT" 2>/dev/null | grep -qF 'no findings' \
  && ok "template § Critique says a run without findings writes 'no findings'" || fail "template § Critique lacks 'no findings'"
# The critic and the judge (agents/research-critic.md, agents/research-judge.md). §5b holds their
# status tokens, tool boundaries and model pins; these pin the exact tool line and the content.
RC="$AG/research-critic.md"; RJ="$AG/research-judge.md"
for f in "$RC" "$RJ"; do
  b=$(basename "$f")
  [ -f "$f" ] || { fail "$b missing"; continue; }
  [ "$(tools_of "$f")" = "Read, Bash, WebFetch" ] && ok "$b tools are exactly 'Read, Bash, WebFetch'" \
    || fail "$b tools are '$(tools_of "$f")', expected 'Read, Bash, WebFetch'"
  for g in 'guides/research-workflow\.md' 'guides/adversarial-review\.md' 'rules/research-discipline\.md'; do
    grep -qE "Read.*$g" "$f" && ok "$b Reads ${g//\\/}" || fail "$b never Reads ${g//\\/}"
  done
  sed -n 's/^description: //p' "$f" | head -1 | grep -qF '/research' \
    && ok "$b description names /research" || fail "$b description never names /research"
done
if [ -f "$RC" ]; then
  for tok in 'critic-A' 'critic-H' 'evidence-first' 'argument-first' 'scope-and-decisions' 'verify-quote.sh' \
             'Zero findings is a valid result' 'unverifiable' '.remember/' '20 lines' 'only the field names'; do
    grep -qF -- "$tok" "$RC" && ok "research-critic.md mentions $tok" || fail "research-critic.md never mentions $tok"
  done
fi
if [ -f "$RJ" ]; then
  for tok in 'UPHELD' 'REFUTED' 'OUTSIDE_RUN' 'question:' '.remember/' '20 lines'; do
    grep -qF -- "$tok" "$RJ" && ok "research-judge.md mentions $tok" || fail "research-judge.md never mentions $tok"
  done
fi
TB=$(sed -n '/^## Tool boundaries and lint$/,/^## /p' "$RW" 2>/dev/null)
for a in research-critic research-judge; do
  printf '%s\n' "$TB" | grep -qE "^\| $a \|" && ok "research-workflow.md tool table has a $a row" \
    || fail "research-workflow.md tool table lacks a $a row"
  printf '%s\n' "$TB" | sed -n '/^Model pins/,/^Only the tool list/p' | grep -qE "^\|.*\b$a\b.*\| \`claude-opus-5-5\`" \
    && ok "research-workflow.md model pins name $a (opus)" || fail "research-workflow.md model pins never name $a as opus"
done

# The lead as author (agents/research-lead.md): draft and return, answer the critique, finish
# after "critique settled", then the Confluence draft, so a draft never carries a superseded claim.
RL="$H/agents/research-lead.md"
if [ -f "$RL" ]; then
  prev=0; order_ok=1
  for st in 'Draft and return' 'Rebuttal' 'Finish' 'Confluence draft'; do
    n=$(grep -nF -- "**$st" "$RL" | head -1 | cut -d: -f1)
    if [ -z "$n" ] || [ "$n" -le "$prev" ]; then order_ok=0; break; fi
    prev=$n
  done
  steps='Draft and return → Rebuttal → Finish → Confluence draft'
  [ "$order_ok" = 1 ] && ok "research-lead.md steps run $steps" \
    || fail "research-lead.md lacks the steps $steps in order"
  for tok in 'REBUTTAL' 'critique:' '## Critique' 'no findings' 'disputed' 'critique settled'; do
    grep -qF -- "$tok" "$RL" && ok "research-lead.md mentions $tok" \
      || fail "research-lead.md never mentions $tok"
  done
  lstep() { sed -n "/\*\*$1/,/\*\*$2/p" "$RL"; } # one step of the lead, by its bold names
  lstep 'Draft and return' 'Rebuttal' | grep -qF '`open` whatever the token' \
    && ok "research-lead.md Draft and return writes status open under critique: on" \
    || fail "research-lead.md Draft and return lacks '\`open\` whatever the token'"
  for tok in 'FIX' 'MAINTAIN' 'OUTSIDE_RUN'; do
    lstep 'Rebuttal' 'Finish' | grep -qF -- "$tok" \
      && ok "research-lead.md Rebuttal step names $tok" \
      || fail "research-lead.md Rebuttal step never names $tok"
  done
  lstep 'Rebuttal' 'Finish' | grep -qF 'Open row naming the cap' \
    && ok "research-lead.md Rebuttal step moves a cap-exhausted FIX to Open" \
    || fail "research-lead.md Rebuttal step lacks 'Open row naming the cap'"
  for tok in 'Lessons' 'answer the disputed questions' 'never `settled`' \
             'disputed <id>: <question> — critic:'; do
    lstep 'Finish' 'Confluence' | grep -qF -- "$tok" \
      && ok "research-lead.md Finish step names $tok" \
      || fail "research-lead.md Finish step never names $tok"
  done
  sed -n '/\*\*Confluence draft/,/^## /p' "$RL" | grep -qE 'only after (step 9|the \*\*Finish)' \
    && ok "research-lead.md Confluence step runs only after the finish" \
    || fail "research-lead.md Confluence step lacks 'only after step 9'"
else
  fail "research-lead.md missing"
fi
for tok in '`open` whatever the token' 'a load-bearing claim moved to Open makes it `PARTIAL`' \
           'disputed <id>: <question> — critic:'; do
  sub 'Closing the run' | grep -qF -- "$tok" && ok "§ Critique › Closing the run names $tok" \
    || fail "§ Critique › Closing the run never names $tok"
done

# task 5: the command runs the critique; the reserve; the index
RC="$H/commands/research.md"; TH="$H/guides/thoroughness.md"; RW="$H/guides/research-workflow.md"
AH=$(grep -m1 '^argument-hint:' "$RC" 2>/dev/null)
for tok in '[--no-critique]' '--critique <investigation-folder>'; do
  printf '%s\n' "$AH" | grep -qF -- "$tok" && ok "research.md argument-hint carries $tok" || fail "research.md argument-hint lacks $tok"
done
RIN=$(sed -n '/^## Input/,/^## New run/p' "$RC" 2>/dev/null)
for tok in 'no findings.md' 'stopped' '--effort=quick' '--no-critique' '--critique <folder>'; do
  printf '%s\n' "$RIN" | grep -qF -- "$tok" && ok "research.md § Input mentions $tok" || fail "research.md § Input never mentions $tok"
done
for tok in 'subagent_type: "research-judge"' 'critique.md' 'disputed' 'critique: on' \
           'guides/research-workflow.md § Critique'; do
  grep -qF -- "$tok" "$RC" 2>/dev/null && ok "research.md mentions $tok" || fail "research.md never mentions $tok"
done
rsec() { sed -n "${1}p" "$RC" 2>/dev/null; } # one command section or step
for pair in 'settled: true|/^## Resume/,/^## Standalone/' 'settled: false|/^## Resume/,/^## Standalone/' \
            'restarts its current round|/^## Resume/,/^## Standalone/' 'never edits|/^- `--critique/,/^## New run/' \
            'rebuttal: unavailable|/^5\. \*\*Critique/,/^6\. /' 'subagent_type: "research-critic"|/^## New run/,/^## Resume/' \
            'STOPPED|/^5\. \*\*Critique/,/^6\. /' 'critique settled|/^6\. \*\*Report/,/^## Resume/'; do
  tok=${pair%%|*}; rg=${pair#*|}
  rsec "$rg" | tr '\n' ' ' | sed 's/  */ /g' | grep -qF -- "$tok" && ok "research.md has $tok in its section" || fail "research.md lacks $tok in its section ($rg)"
done
for tok in '--no-critique' '--effort=quick' 'below the floor'; do
  rsec '/^3\. \*\*Dispatch/,/^4\. /' | tr '\n' ' ' | sed 's/  */ /g' | grep -qF -- "$tok" && ok "research.md step 3 carries the off condition $tok" || fail "research.md step 3 lacks the off condition $tok"
done
rsec '/^## Input/,/^## New run/' | grep -qF 'critic width ×' && fail "research.md § Input restates the reserve formula" || ok "research.md names the reserve by section only"
RS3=$(sed -n '/^3\. \*\*Dispatch/,/^4\. /p' "$RC" 2>/dev/null)
printf '%s\n' "$RS3" | grep -qF 'the whole ceiling' && fail "research.md step 3 still passes the whole ceiling" || ok "research.md step 3 no longer passes the whole ceiling"
printf '%s\n' "$RS3" | grep -qF 'reserve' && ok "research.md step 3 names the reserve" || fail "research.md step 3 lacks 'reserve'"
printf '%s\n' "$RS3" | grep -qF 'critique: on' && ok "research.md step 3 capsule carries critique: on | off" || fail "research.md step 3 capsule lacks critique: on"
grep -qF 'the reserve is 0' "$TH" 2>/dev/null && ok "thoroughness.md: the reserve is 0 with the critique off" || fail "thoroughness.md lacks 'the reserve is 0'"
RS3L=$(printf '%s\n' "$RS3" | tr '\n' ' ' | sed 's/  */ /g')
printf '%s\n' "$RS3L" | grep -qF 'critique: on | off` line' && ok "research.md step 3 persists critique in lead.txt" || fail "research.md step 3 lead.txt sentence lacks the critique line"
RRS=$(rsec '/^## Resume/,/^## Standalone/' | tr '\n' ' ' | sed 's/  */ /g')
printf '%s\n' "$RRS" | grep -qF 'critique: off' && ok "research.md Resume handles critique: off" || fail "research.md Resume lacks critique: off"
printf '%s\n' "$RS3L" | grep -qF 'below the floor' && ok "research.md step 3 ignores a below-floor critic width" || fail "research.md step 3 lacks 'below the floor'"
printf '%s\n' "$RS3L" | grep -qF 'knobs.width.research-critic' && fail "research.md step 3 still uses a zero critic width as an off switch" || ok "research.md step 3: no width-0 off switch"
rsec '/^## Input/,/^## New run/' | grep -qF 'zero critic width' && fail "research.md § Input still has the zero-width off switch" || ok "research.md § Input: no zero-width off switch"
grep -qF 'critic width ×' "$RW" 2>/dev/null && fail "research-workflow.md restates the reserve formula" || ok "research-workflow.md names the reserve by section only"
printf '%s\n' "$RRS" | grep -qF 'one per id' && ok "research.md Resume sends the disputed-close answers" || fail "research.md Resume lacks 'one per id'"
printf '%s\n' "$RRS" | grep -qF 're-send' && ok "research.md Resume re-sends a failed 'critique settled'" || fail "research.md Resume lacks 're-send'"
rsec '/^6\. \*\*Report/,/^## Resume/' | grep -qF 'critique: off' && ok "research.md Report has the critique: off form" || fail "research.md Report lacks critique: off"
lstep 'Draft and return' 'Rebuttal' | grep -qF 'not run' && ok "research-lead.md critique: off drops the Critique block" || fail "research-lead.md Draft and return lacks 'not run'"
grep -qF 'Until the research critique' "$TH" 2>/dev/null && fail "thoroughness.md keeps the 'Until the research critique lands' clause" || ok "thoroughness.md dropped the 'Until the research critique lands' clause"
grep -qF 'step 8.3' "$RW" 2>/dev/null && fail "research-workflow.md still says research-lead.md step 8.3" || ok "research-workflow.md cites the Confluence step as step 10.3"
grep -qF 'research-lead.md step 10.3' "$RW" 2>/dev/null || fail "research-workflow.md lacks 'research-lead.md step 10.3'"
CR=$(grep -F '| Research team |' "$H/CLAUDE.md" 2>/dev/null)
for a in research-critic research-judge; do
  printf '%s\n' "$CR" | grep -qF "$a" && ok "CLAUDE.md research-team row lists $a" || fail "CLAUDE.md research-team row lacks $a"
  for g in adversarial-review research-workflow; do
    grep -E "^\| \[$g\.md\]" "$H/CLAUDE.md" | grep -qF "$a" && ok "CLAUDE.md $g.md row lists $a" || fail "CLAUDE.md $g.md row lacks $a"
  done
  grep -F 'Required reading' "$H/rules/research-discipline.md" | grep -qF "$a" || sed -n '1,10p' "$H/rules/research-discipline.md" | tr '\n' ' ' | grep -qF "$a" \
    && ok "research-discipline.md Required reading names $a" || fail "research-discipline.md Required reading lacks $a"
done
GR=$(grep -F '`review-bash-gate.sh`' "$HM" 2>/dev/null)
for tok in research-critic research-judge adversarial-reviewer review-judge 'git grep' 'verify-quote.sh'; do
  printf '%s\n' "$GR" | grep -qF -- "$tok" && ok "harness-maintenance.md gate row names $tok" || fail "harness-maintenance.md gate row lacks $tok"
done
U=$(grep -m1 '^argument-hint:' "$RC" 2>/dev/null | sed 's/^argument-hint: //; s/^"//; s/"$//')
grep -qF -- "Usage: /research $U" "$RC" 2>/dev/null && ok "research.md usage line still matches the argument-hint" || fail "research.md usage line differs from the argument-hint"

echo "== 5j. Host project with \"type\": \"module\" (2026-11-05) =="
# The harness's scripts are CommonJS. In a project whose root package.json says "type": "module",
# Node loaded them as ES modules and require() threw: project-config read nothing (git-guard and
# lock-gate fell back to defaults), js-yaml failed (the quote gate denied every web-reader) and
# eslint-summary never ran (measured 2026-11-05). They are .cjs, which Node always loads as
# CommonJS. Not a .claude/package.json: in a project that does not ignore .claude/, workspace globs,
# Jest and bundlers would take .claude/ for a package, and ES modules are the default to keep.
[ ! -e "$H/package.json" ] && ok "harness ships no package.json (.claude/ is no package to workspace tools)" \
  || fail "harness ships a package.json (workspace tools would take .claude/ for a package)"
# Which .js files are a problem, decided once by hooks/lib/esm-js.cjs (also used by install.sh and
# session-context.sh): a harness-owned one always (manifest entries, or everything when there is no
# manifest, as in core/); a project-owned one only where Node would load it as an ES module (its
# nearest package.json says "type": "module"). runs/, investigations/, .harness-retired/ are skipped.
EJ="$H/hooks/lib/esm-js.cjs"
# A session in a freshly installed ESM project must know the rule before anything fails: CLAUDE.md says it.
tr '\n' ' ' < "$H/CLAUDE.md" | grep -qF 'hooks and scripts you add under `.claude/` must be `.cjs` or `.mjs` too' \
  && ok "CLAUDE.md tells sessions that project .claude/ scripts are .cjs/.mjs in an ESM host" || fail "CLAUDE.md does not tell sessions the .cjs/.mjs rule for project .claude/ scripts"
check "hooks/lib/esm-js.cjs exists" test -f "$EJ"
# 2026-12-03: a worktree under .claude/worktrees/ carries the repo's own .js; they are not .claude's
EW=$(mktemp -d); mkdir -p "$EW/.claude/worktrees/x/apps" "$EW/.claude/hooks/project"
printf '{"type":"module"}\n' > "$EW/package.json"; printf '{"type":"module"}\n' > "$EW/.claude/worktrees/x/package.json"
: > "$EW/.claude/worktrees/x/apps/eslint.config.js"; : > "$EW/.claude/hooks/project/p.js"
printf '# m\nversion x\nsource y\npacks browser node-ts\nabc  hooks/z.cjs\n' > "$EW/.claude/.harness-manifest"
EWO=$(node "$EJ" "$EW/.claude")
{ ! printf '%s\n' "$EWO" | grep -q 'worktrees/'; } && printf '%s\n' "$EWO" | grep -qx 'esm hooks/project/p.js' \
  && ok "esm-js skips .claude/worktrees/ and still reports a project .js in an ESM host" || fail "esm-js: '$(printf '%s' "$EWO" | paste -sd';')'"
rm -rf "$EW"
ejf() { # ejf <label> <expected output, sorted, one "kind path" per line> <root package.json type or -> <setup…>
  local label="$1" want="$2" ty="$3" d got; shift 3; d=$(mktemp -d); mkdir -p "$d/.claude"
  [ "$ty" = - ] || printf '{"type":"%s"}\n' "$ty" > "$d/package.json"
  (cd "$d/.claude" && eval "$@")
  got=$(node "$EJ" "$d/.claude" 2>&1 | sort | tr '\n' ';'); rm -rf "$d"
  [ "$got" = "$want" ] && ok "esm-js: $label" || fail "esm-js: $label → '$got' (expected '$want')"
}
MANF='printf "# m\nversion x\n%s  hooks/lib/a.js\n" h > .harness-manifest; mkdir -p hooks/lib hooks/project scripts/perf runs; : > hooks/lib/a.js; : > hooks/project/p.js; : > scripts/perf/s.js; : > runs/r.js'
ejf "non-ESM host: only the harness-owned .js"        "harness hooks/lib/a.js;" -        "$MANF"
ejf "ESM host: harness and project .js, not runs/"    "esm hooks/project/p.js;esm scripts/perf/s.js;harness hooks/lib/a.js;type module;" module "$MANF"
ejf "ESM host, project .cjs/.mjs are fine"            "type module;" module 'printf "# m\nversion x\n" > .harness-manifest; mkdir -p hooks/project; : > hooks/project/p.cjs; : > hooks/project/q.mjs'
ejf "ESM root but .claude/package.json commonjs"      "" module 'printf "# m\nversion x\n" > .harness-manifest; printf "{\"type\":\"commonjs\"}" > package.json; mkdir -p hooks/project; : > hooks/project/p.js'
ejf "no manifest: every .js is the harness's"         "harness scripts/x.js;" -          'mkdir -p scripts; : > scripts/x.js'
EJ_OUT=$(node "$EJ" "$H" 2>&1) && EJ_OUT=$(printf '%s\n' "$EJ_OUT" | grep -v '^type ')
[ -z "$EJ_OUT" ] && ok "no .js that breaks here (harness-owned bare .js, or project .js under an ESM host)" \
  || fail "these .js files break or will break in a \"type\": \"module\" host; rename them .cjs (CommonJS) or .mjs: $(printf '%s\n' "$EJ_OUT" | tr '\n' ' ')"
EH=$(mktemp -d); printf '{"name":"esm-host","type":"module"}\n' > "$EH/package.json"; cp -r "$H" "$EH/.claude"
printf '# Project facts\n\n```json harness\n{\n  "thoroughness": {"preset": "thorough"}\n}\n```\n' > "$EH/.claude/project.md"
node -e "require('$EH/.claude/vendor/js-yaml.min.cjs').load('a: 1')" >/dev/null 2>&1 \
  && ok "ESM host: vendored js-yaml loads" || fail "ESM host: vendored js-yaml does not load (the quote gate would deny every web-reader)"
[ "$(CLAUDE_PROJECT_DIR="$EH" node "$EH/.claude/hooks/lib/project-config.cjs" thoroughness.preset 2>/dev/null)" = thorough ] \
  && ok "ESM host: project-config reads project.md" || fail "ESM host: project-config reads nothing (hooks fall back to defaults)"
if pack_on node-ts; then   # in the repo the script is the pack's, not core's: copy it where it installs
  [ -f "$EH/.claude/scripts/eslint-summary.cjs" ] || cp -p "$ES" "$EH/.claude/scripts/" 2>/dev/null
  echo '[]' > "$EH/eslint.json"
  node "$EH/.claude/scripts/eslint-summary.cjs" "$EH/eslint.json" >/dev/null 2>&1 \
    && ok "ESM host: eslint-summary runs" || fail "ESM host: eslint-summary does not run"
else
  pskip "ESM host: eslint-summary runs" node-ts
fi
rm -rf "$EH"
# project.md is project-owned and the installer never rewrites it, so a harness file it names
# (the lint recipe names .claude/scripts/eslint-summary.cjs) must still exist after an update.
stale_paths() { # stale_paths <project.md> <harness dir>: harness paths it names that do not exist (in the repo: in core or a pack)
  grep -oE '\.claude/(hooks|scripts|vendor)/[A-Za-z0-9_./-]+' "$1" 2>/dev/null | sort -u | while read -r p; do
    [ -e "$2/${p#.claude/}" ] || { [ "$PACK_SRC" = 1 ] && ls "$ROOT"/packs/*/"${p#.claude/}" >/dev/null 2>&1; } || printf '%s ' "$p"; done
}
SPF=$(mktemp -d); printf '| Lint | x | then `node .claude/scripts/eslint-summary.js r.json` |\n' > "$SPF/project.md"
[ -n "$(stale_paths "$SPF/project.md" "$H")" ] && ok "stale-path check catches a renamed harness file in project.md" || fail "stale-path check misses .claude/scripts/eslint-summary.js"
rm -rf "$SPF"
PMD="$H/project.md"; [ "$H" = "$ROOT/core" ] && PMD="$ROOT/project-template/project.md"
SP_STALE=$(stale_paths "$PMD" "$H")
[ -z "$SP_STALE" ] && ok "project.md names only harness files that exist" || fail "project.md names harness files that are not installed (update its commands, or select the pack that ships them): $SP_STALE"

echo "== 5k. Bug mode: /fix-bug (2026-11-11) =="
WF="$H/guides/ai-workflow.md"
BM=$(sed -n '/^## Bug mode/,/^## Mechanical enforcement/p' "$WF" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
[ -n "$BM" ] && ok "ai-workflow.md has ## Bug mode" || fail "ai-workflow.md lacks ## Bug mode"
btok() { # btok <token> <agent-basename>: word match in the guide and the agent file
  if grep -qw -- "$1" "$WF" && grep -qw -- "$1" "$H/agents/$2"; then ok "'$1' in ai-workflow.md + $2"
  else fail "'$1' missing from ai-workflow.md or $2"; fi
}
grep -qF 'step: diagnosis | decisions | planning | spec-review | red | coding | testing | reviewing | gate | readiness | done' "$WF" \
  && ok "state block: step enum carries the bug steps and readiness in order" || fail "state block: step enum lacks the bug steps or readiness (between gate and done)"
# readiness Task 4: bug mode hands over to § Procedure through Finish, Readiness included, and repeats none of its rules
B7T=$(sed -n '/^\*\*B7\. Fix\.\*\*/,/^## /p' "$WF" | tr '\n' ' ' | sed 's/  */ /g')
printf '%s' "$B7T" | grep -qF '§ Procedure steps 3 to 8 (coding, testing, reviewing, gate, readiness, finish)' \
  && ok "B7: § Procedure steps 3 to 8, Readiness between gate and finish" || fail "B7 does not hand over to § Procedure steps 3 to 8 with readiness between gate and finish"
printf '%s' "$BM" | grep -qE 'FIX FROM READINESS|readiness\.max_iter|gate_iter\+\+' \
  && fail "## Bug mode restates the readiness loop (it lives in § Procedure step 7)" || ok "## Bug mode points at the Readiness step, restates none of it"
for tok in 'mode: feature | bug' 'bug_ticket' 'fix_ticket' 'investigations:' 'repro: pending | REPRODUCED | waived (D<n>)'; do
  grep -qF -- "$tok" "$WF" && ok "state block carries $tok" || fail "state block lacks $tok"
done
for tok in 'kind: incident' 'status: settled' 'superseded_by' 'research.md § New run' 'research.md § Resume' \
           'NO_BUILD_NEEDED' 'AskUserQuestion' 'findings.md` is not touched' 'diagnosis:' \
           'SPEC REVIEW' 'FIX FROM SPEC REVIEW' 'One pass' 'RED CHECK' 'not_executable' \
           '.claude/runs/<run-slug>-evidence/' 'One widening per run' 'Never proceed silently' \
           'is the owner'"'"'s waiver' 'one ceiling per phase' 'expected (fixed)' 'no fresh lead'; do
  printf '%s' "$BM" | grep -qF -- "$tok" && ok "## Bug mode: $tok" || fail "## Bug mode lacks: $tok"
done
printf '%s' "$BM" | grep -qE 'branch gate.*after Red|after Red.*branch gate' && ok "## Bug mode: the branch gate runs after Red" || fail "## Bug mode: branch gate position unspecified"
sed -n '/^### Resume/,/^## Procedure/p' "$WF" | tr '\n' ' ' | grep -qF 'absent means `feature`' \
  && ok "§ Resume: a run document without mode is a feature run" || fail "§ Resume: no rule for a run document without mode"
sed -n '/^## Procedure/,/^## Bug mode/p' "$WF" | grep -qE 'RED CHECK|SPEC REVIEW' \
  && fail "§ Procedure carries a bug step (a feature run must read none)" || ok "§ Procedure carries no bug step"
grep -qE 'status: READY_FOR_HUMAN_APPLY.*NO_BUILD_NEEDED.*NOT_REPRODUCED' "$WF" \
  && ok "lead block lists NO_BUILD_NEEDED and NOT_REPRODUCED" || fail "lead block lacks the bug-mode final statuses"
grep -qF '/fix-bug' "$WF" && ok "ai-workflow.md names /fix-bug as an entry point" || fail "ai-workflow.md never names /fix-bug"

PL="$H/agents/planner.md"; ST="$H/templates/spec-template.md"
btok 'diagnosis' planner.md
for tok in 'FIX FROM SPEC REVIEW' 'repro: yes' 'expected (unfixed)' 'expected (fixed)' 'waived (D<n>)' 'revis'; do
  grep -qF -- "$tok" "$PL" && ok "planner.md: $tok" || fail "planner.md lacks: $tok"
done
has_tool "$PL" Edit && ok "planner has Edit (spec fixes after the spec review)" || fail "planner lacks Edit"
for t in Bash Agent; do has_tool "$PL" "$t" && fail "planner must not have $t" || ok "planner has no $t"; done
grep -qF 'Do not run Bash' "$PL" && ok "planner.md still forbids Bash" || fail "planner.md lost the Bash boundary"
for tok in 'repro: yes' 'expected (unfixed)' 'expected (fixed)'; do
  grep -qF -- "$tok" "$ST" && ok "spec-template.md: $tok" || fail "spec-template.md lacks: $tok"
done

btok 'SPEC_APPROVED' reviewer.md
btok 'SPEC_CHANGES_REQUESTED' reviewer.md
btok 'REPRODUCED' tester.md
btok 'NOT_REPRODUCED' tester.md
btok 'not_executable' tester.md
grep -qF 'SPEC REVIEW' "$H/agents/reviewer.md" && ok "reviewer.md knows the SPEC REVIEW brief" || fail "reviewer.md lacks the SPEC REVIEW brief"
TS="$H/agents/tester.md"
for tok in 'RED CHECK' 'repro: yes' 'expected (unfixed)' 'expected (fixed)' 'positive_control' '.claude/runs/<run-slug>-evidence/'; do
  grep -qF -- "$tok" "$TS" && ok "tester.md: $tok" || fail "tester.md lacks: $tok"
done
grep -qF '/tmp/tester-' "$TS" && fail "tester.md still writes evidence to /tmp" || ok "tester.md writes no evidence to /tmp"
grep -qE 'On failure, capture evidence' "$TS" && fail "tester.md captures evidence on failure only" || ok "tester.md captures evidence on success too"
CODER="$H/agents/coder.md"
grep -qF 'repro:' "$CODER" && grep -qiF 'does not reproduce again' "$CODER" && ok "coder.md: the lead's repro state is the confirmation in bug mode" || fail "coder.md: bug-mode repro confirmation unspecified"
grep -qiF 'standby' "$CODER" && grep -qF 'the spec is final' "$CODER" && ok "coder.md: standby until the spec is final (bug mode)" || fail "coder.md: no bug-mode standby"

FB="$H/commands/fix-bug.md"; FF="$H/commands/feature-flow.md"
check "commands/fix-bug.md exists" test -f "$FB"
grep -qE 'Read.*ai-workflow\.md' "$FB" 2>/dev/null && ok "fix-bug Reads ai-workflow.md" || fail "fix-bug never Reads ai-workflow.md"
for tok in 'Bug mode' '--run-research' '--fix-ticket=' '--spec=' '--resume' '--no-test' '--max-gate-iter' \
           'commands/research.md' 'kind: incident' 'mode: bug' 'switchboard' 'by agent id' 'every id is dead' \
           'AskUserQuestion' 'agent: lead' 'NO_BUILD_NEEDED' 'NOT_REPRODUCED' 'NEEDS_OWNER' 'cost line' \
           'one ceiling per phase' 'waiver'; do
  grep -qF -- "$tok" "$FB" 2>/dev/null && ok "fix-bug mentions $tok" || fail "fix-bug never mentions $tok"
done
grep -qE '^### Step' "$FB" 2>/dev/null && fail "fix-bug holds procedure steps; they belong in ai-workflow.md § Bug mode" || ok "fix-bug holds no procedure step"
hint=$(grep -m1 '^argument-hint:' "$FB" 2>/dev/null)
for f in $(grep -m1 '^argument-hint:' "$FF" | grep -oE -- '--[a-z-]+'); do
  printf '%s' "$hint" | grep -qF -- "$f" && ok "fix-bug argument-hint carries $f" || fail "fix-bug argument-hint lacks $f"
done
sed -n '/^## Resume/,/^## /p' "$FF" | tr '\n' ' ' | grep -qF 'mode' && ok "feature-flow § Resume follows the run document's mode" || fail "feature-flow § Resume ignores mode"
grep -qF 'Never skip the branch gate' "$FB" 2>/dev/null && ok "fix-bug keeps the branch gate (after Red)" || fail "fix-bug drops the branch gate"
grep -qF 'readiness' "$FB" 2>/dev/null && ok "fix-bug names the readiness step" || fail "fix-bug never names the readiness step"

TH="$H/guides/thoroughness.md"
grep -qF '/fix-bug' "$TH" && ok "thoroughness.md lists /fix-bug as a consumer" || fail "thoroughness.md never names /fix-bug"
sed -n '/Agent ceiling/,/^## /p' "$TH" | tr '\n' ' ' | grep -qF 'one ceiling per phase' && ok "thoroughness.md § Agent ceiling: /fix-bug counts per phase" || fail "thoroughness.md § Agent ceiling: /fix-bug ceiling unspecified"
[ "$(grep -c '/fix-bug' "$H/CLAUDE.md")" -ge 2 ] && ok "CLAUDE.md lists /fix-bug (guides table and teams table)" || fail "CLAUDE.md does not list /fix-bug twice"
grep -qF '/fix-bug' "$H/rules/bug-fixes.md" && ok "bug-fixes.md names /fix-bug" || fail "bug-fixes.md never names /fix-bug"
if [ "$H" = "$ROOT/core" ]; then
  grep -qF '/fix-bug' "$ROOT/README.md" && ok "README names /fix-bug" || fail "README never names /fix-bug"
  grep -qE '^Status: .*implemented on ' "$ROOT/docs/2026-11-11-fix-bug-design.md" && ok "fix-bug design Status says implemented" || fail "fix-bug design Status not updated"
fi

# final-review fix pass (2026-11-11): overlapping B1 outcomes, the waiver's state, the --spec
# entry, counts that survive a resume, and cases that passed on wrong content
BM=$(sed -n '/^## Bug mode/,/^## Mechanical enforcement/p' "$WF" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
bm() { printf '%s' "$BM" | grep -qF -- "$1" && ok "## Bug mode: $1" || fail "## Bug mode lacks: $1"; }
bm 'the newest `kind: incident` folder for the bug ticket'
bm 'none settled and none open'
bm 'Older folders that are `open`, `stopped` or `on-hold` are ignored'
bm 'the run this command just ran'
bm 'as `kind: incident`'
bm 'stopped by the owner'
bm 'Ask the owner: resume it, plan from it as it stands, run a delta, or stop'
bm 'never resumed while `repro: pending`'
bm 'A `NOT_REPRODUCED` after the widening'
bm 'against the investigations'
bm 'In bug mode the branch gate runs after Red, not at the start'
bm 'sets no `step: coding`'
bm "named from the spec's filename stem"
bm 'Under `--auto` the standby Planner applies them; otherwise the lead does'
bm 'context is at risk'
B2T=$(sed -n '/^\*\*B2\. Decisions/,/^\*\*B3\. Planning/p' "$WF" | tr '\n' ' ' | sed 's/  */ /g')
printf '%s' "$B2T" | grep -qF 'write `repro: waived (D<n>)`' && ok "B2: a waiver answer sets repro: waived" || fail "B2: a waiver answer never sets repro: waived"
printf '%s' "$B2T" | grep -qF 'final `NOT_REPRODUCED`' && ok "B2: stopping on the repro question has a final status" || fail "B2: stopping on the repro question has no final status"
NT=$(sed -n '/^\*\*`--no-test`\*\*/,/^\*\*B1\. Diagnosis/p' "$WF" | tr '\n' ' ' | sed 's/  */ /g')
for tok in 'by: owner' '`--spec` included' 'repro: waived (D<n>)' 'citing'; do
  printf '%s' "$NT" | grep -qF -- "$tok" && ok "--no-test waiver: $tok" || fail "--no-test waiver lacks: $tok"
done
printf '%s' "$NT" | grep -qF 'hunters read that decision' && fail "--no-test waiver: hunters never read decisions (adversarial-review.md)" || ok "--no-test waiver claims no hunter read of decisions"
SB=$(sed -n '/^state:/,/^```/p' "$WF")
for tok in '  spec: ' '  plan: ' '  widened: no | yes' '  red_refix: no | yes'; do
  printf '%s\n' "$SB" | grep -qF -- "$tok" && ok "state block carries '$tok'" || fail "state block lacks '$tok'"
done
sed -n '/^### Resume/,/^## Procedure/p' "$WF" | tr '\n' ' ' | sed 's/  */ /g' | grep -qF 'revises the recorded pair' && ok "§ Resume: planning with a recorded spec revises it" || fail "§ Resume: a resumed widening would write a second pair"
sed -n '/^## Resume/,/^## /p' "$H/commands/feature-flow.md" | tr '\n' ' ' | sed 's/  */ /g' | grep -qF 'The state block'"'"'s `mode` decides the path' && ok "feature-flow § Resume: the state block's mode decides the path" || fail "feature-flow § Resume: mode rule not stated"
grep -qE 'RED CHECK|SPEC REVIEW' "$H/commands/fix-bug.md" && fail "fix-bug.md carries a brief's text (RED CHECK / SPEC REVIEW belong in the guide)" || ok "fix-bug.md carries no brief text"
grep -qF 'References list the investigation folders' "$H/agents/planner.md" && ok "planner.md: References list the investigation folders (Reviewer reads them)" || fail "planner.md: Reviewer is never given the diagnosis"
grep -qF 'read their text in the run document' "$H/agents/planner.md" && ok "planner.md: decision ids are read in the run document" || fail "planner.md: a subagent Planner gets decision ids with no text"
grep -qF 'no `repro: yes` scenario' "$H/agents/tester.md" && ok "tester.md: a red check with no repro scenario is not REPRODUCED" || fail "tester.md: zero repro scenarios would read as REPRODUCED"

# smoke findings (2026-11-12, first real /fix-bug run): the source tree is named, a scenario
# that was not driven is never `pass`, and the run document is never condensed
WFF=$(tr '\n' ' ' < "$WF" | sed 's/  */ /g')
sed -n '/^state:/,/^```/p' "$WF" | grep -qF '  source_tree: ' && ok "state block carries source_tree" || fail "state block lacks source_tree"
for tok in 'Every brief names the source tree' 'git -C <source_tree>' 'never condensed' 'not verified'; do
  printf '%s' "$WFF" | grep -qF -- "$tok" && ok "ai-workflow.md: $tok" || fail "ai-workflow.md lacks: $tok"
done
sed -n '/^### Resume/,/^## Procedure/p' "$WF" | grep -qF 'source_tree' && ok "§ Resume keeps source_tree" || fail "§ Resume drops source_tree"
grep -m1 '^argument-hint:' "$H/commands/fix-bug.md" | grep -qF -- '--tree=' && ok "fix-bug argument-hint carries --tree=" || fail "fix-bug argument-hint lacks --tree="
grep -qF -- '`--tree=<path>`' "$H/commands/fix-bug.md" && ok "fix-bug § Input explains --tree" || fail "fix-bug § Input lacks --tree"
grep -qiF 'condense' "$H/commands/fix-bug.md" && ok "fix-bug: the lead never condenses a block" || fail "fix-bug: nothing forbids condensing the run document"
for a in coder tester reviewer; do
  grep -qF 'source tree' "$H/agents/$a.md" && ok "$a.md knows the source tree" || fail "$a.md never mentions the source tree"
done
btok 'not_run' tester.md
grep -qF 'never `pass`' "$H/agents/tester.md" && ok "tester.md: a scenario that was not driven is never pass" || fail "tester.md: an undriven scenario can be reported as pass"

echo "== 5l. Packs (2026-12-02) =="
# pack helper self-test, in the repo and in an install: a temp manifest naming only node-ts
PM=$(mktemp); printf 'version x\npacks node-ts\n' > "$PM"
{ ( PACK_SRC=0; PACK_MANIFEST="$PM"; pack_on node-ts && ! pack_on browser ) && [ "$( PACK_SRC=0; PACK_MANIFEST="$PM"; pf browser rules/x.md )" = "$H/rules/x.md" ]; } && ok "pack_on / pf follow the manifest's packs line" || fail "pack_on / pf do not follow the manifest's packs line"
printf 'version x\n' > "$PM"
( PACK_SRC=0; PACK_MANIFEST="$PM"; pack_on browser ) && ok "pack_on: no packs line means all packs (pre-packs install)" || fail "pack_on: no packs line did not mean all packs"
printf 'version x\npacks\n' > "$PM"
( PACK_SRC=0; PACK_MANIFEST="$PM"; pack_on node-ts ) && fail "pack_on: a bare packs line (none installed) still says node-ts is on" || ok "pack_on: a bare packs line means no pack"
[ "$(pskip 'x thing' browser)" = '  SKIP  x thing (pack browser not installed)' ] && ok "pskip prints the skip line" || fail "pskip does not print the skip line"
rm -f "$PM"
# Surfaces (Task 4): core roles route each scenario to the testing guide for its surface and say what
# happens when there is none; the browser "how" lives in the browser pack's testing guide.
for a in tester repro-driver planner incident-investigator; do
  grep -qF 'testing guide for its surface' "$H/agents/$a.md" && ok "$a.md routes scenarios to the testing guide for its surface" || fail "$a.md never routes to the testing guide for its surface"
done
for a in tester repro-driver; do
  grep -qF 'no testing guide for <surface>' "$H/agents/$a.md" && ok "$a.md: no testing guide → 'no testing guide for <surface>'" || fail "$a.md lacks the no-testing-guide outcome"
done
grep -qF 'no testing guide for' "$H/agents/planner.md" && ok "planner.md lists a missing testing guide under Open Questions" || fail "planner.md lacks the missing-testing-guide note"
grep -qF 'surface:' "$H/templates/spec-template.md" && ok "spec-template.md: each scenario names its surface:" || fail "spec-template.md has no surface: line"
grep -qF 'surface:' "$H/agents/incident-investigator.md" && ok "incident-investigator.md: the repro brief names its surface:" || fail "incident-investigator.md: the repro brief has no surface:"
for a in tester repro-driver; do
  PK_BAD=$(grep -v '^tools:' "$H/agents/$a.md" | grep -oE 'navigate_page|take_snapshot|evaluate_script|emulate|list_pages' | sort -u | paste -sd' ')
  [ -z "$PK_BAD" ] && ok "$a.md names no browser tool outside its tools: line" || fail "$a.md names browser tools outside tools: $PK_BAD"
done
if pack_on browser; then
  TG=$(pf browser guides/packs/browser/testing.md)
  for tok in navigate_page ignoreCache getBoundingClientRect thisisunsafe list_pages 'AWAITING_HUMAN'; do
    grep -qF -- "$tok" "$TG" 2>/dev/null && ok "browser testing guide: $tok" || fail "browser testing guide lacks: $tok"
  done
  grep -qE '^\| *\[?`?testing\.md.*\| *`?browser`? *\| *[^|]+\|$' "$(pf browser rules/packs/browser/index.md)" && ok "browser pack index: testing.md row with Surface browser" || fail "browser pack index has no testing.md row with Surface browser"
else
  pskip "browser testing guide tokens and index row" browser
fi
for a in tester repro-driver planner incident-investigator; do
  grep -qF '(absent: `browser`)' "$H/agents/$a.md" && ok "$a.md: a scenario with no surface: is browser" || fail "$a.md never says (absent: \`browser\`)"
done
# Browser verification (Task 5): core verifies on any surface; the browser "how" is the browser pack's verification rule.
PK_BAD=$(grep -oE 'chrome-devtools|navigate_page|iPhone|HSTS' "$H/rules/verification.md" | sort -u | paste -sd' ')
[ -z "$PK_BAD" ] && ok "core verification.md names no browser tool or browser pitfall" || fail "core verification.md still names: $PK_BAD"
PK_BAD=""
grep -qE 'getBoundingClientRect|console\.error' "$H/rules/research-discipline.md" && PK_BAD="$PK_BAD research-discipline.md"
grep -qF 'chrome-devtools' "$H/rules/plugin-skills.md" && PK_BAD="$PK_BAD plugin-skills.md"
grep -qE 'cookie|device emulation|browser' "$H/rules/bug-fixes.md" && PK_BAD="$PK_BAD bug-fixes.md"
sed -n '/^## 2\. /,/^## 2b/p' "$H/rules/multi-session.md" | grep -vF 'chrome-devtools MCP Chrome profile' | grep -qE 'Lighthouse|headless Chrome' && PK_BAD="$PK_BAD multi-session.md§2"   # the profile row is the harness's own Chrome: it stays
sed -n '/^## Verification rule/,/^## /p' "$H/guides/ai-workflow.md" | grep -qE 'Chrome|ignoreCache|evaluate_script|curl' && PK_BAD="$PK_BAD ai-workflow.md§Verification"
grep -F '[verification.md](./rules/verification.md)' "$H/CLAUDE.md" | grep -qF 'browser' && PK_BAD="$PK_BAD CLAUDE.md(verification.md line)"
[ -z "$PK_BAD" ] && ok "core rules and guides verify without browser specifics (they are the browser pack's)" || fail "core still carries browser specifics:$PK_BAD"
if pack_on browser; then
  BV=$(pf browser rules/packs/browser/verification.md)
  { [ -f "$BV" ] && paths_of "$BV" | grep -qxF '**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,html,css,scss,sass,less}' && paths_of "$BV" | grep -qxF '**/*.cshtml'; } \
    && ok "browser verification rule exists with the web paths: globs" || fail "browser verification rule missing, or its paths: lack the web globs"
  for tok in initScript HSTS iPhone thisisunsafe getBoundingClientRect console.error Lighthouse 'headless Chrome' 'chrome-devtools MCP'; do
    grep -qF -- "$tok" "$BV" 2>/dev/null && ok "browser verification rule: $tok" || fail "browser verification rule lacks: $tok"
  done
  TG=$(pf browser guides/packs/browser/testing.md)
  for tok in 'cookie state' 'device emulation' 'throttling'; do
    grep -qF -- "$tok" "$TG" 2>/dev/null && ok "browser testing guide: repro conditions name $tok" || fail "browser testing guide: repro conditions lack $tok"
  done
  grep -qF '](./verification.md)' "$(pf browser rules/packs/browser/index.md)" && ok "browser pack index lists its verification rule" || fail "browser pack index does not list its verification rule"
else
  pskip "browser verification rule, repro conditions and index line" browser
fi
# node-ts (Task 6): core lints, documents and kills processes in neutral words; the Node and TypeScript
# specifics (the ESLint recipe and eslint-summary.cjs, JSDoc, import aliases, nodemon, node_modules) are the node-ts pack's.
PK_BAD=""
grep -qE 'JSDoc|string\.ts|plain `node`|import aliases' "$H/rules/code-conventions.md" && PK_BAD="$PK_BAD code-conventions.md"
grep -qiE 'eslint' "$H/rules/delegation.md" && PK_BAD="$PK_BAD delegation.md"
grep -qiE 'eslint' "$H/agents/runner.md" && PK_BAD="$PK_BAD runner.md"
grep -qwF 'tsc' "$H/agents/reviewer.md" && PK_BAD="$PK_BAD reviewer.md"
grep -qE 'JSDoc|import aliases' "$H/agents/coder.md" && PK_BAD="$PK_BAD coder.md"
grep -qE 'node_modules|import-alias' "$H/agents/searcher.md" && PK_BAD="$PK_BAD searcher.md"
grep -qE 'node_modules|nodemon' "$H/rules/multi-session.md" && PK_BAD="$PK_BAD multi-session.md"
grep -qF 'nodemon' "$H/agents/tester.md" && PK_BAD="$PK_BAD tester.md"
grep -F '[code-conventions.md](./rules/code-conventions.md)' "$H/CLAUDE.md" | grep -qF 'JSDoc' && PK_BAD="$PK_BAD CLAUDE.md(code-conventions.md line)"
[ -z "$PK_BAD" ] && ok "core rules and agents carry no Node/TypeScript specifics (they are the node-ts pack's)" || fail "core still carries Node/TypeScript specifics:$PK_BAD"
if pack_on node-ts; then
  NTC=$(pf node-ts rules/packs/node-ts/conventions.md); NL=$(pf node-ts guides/packs/node-ts/lint.md); NI=$(pf node-ts rules/packs/node-ts/index.md)
  { [ -f "$NTC" ] && [ "$(paths_of "$NTC")" = '**/*.{ts,tsx,js,jsx,mjs,cjs}' ]; } && ok "node-ts conventions rule exists with the TS/JS paths: glob" || fail "node-ts conventions rule missing, or its paths: are not the TS/JS glob"
  for tok in JSDoc 'import aliases' string.ts 'plain `node`' nodemon node_modules 'as any' tsc; do
    grep -qF -- "$tok" "$NTC" 2>/dev/null && ok "node-ts conventions rule: $tok" || fail "node-ts conventions rule lacks: $tok"
  done
  for tok in '-f json' 'node .claude/scripts/eslint-summary.cjs' TOTAL RULE ERROR_FILE CHANGED_ERROR CHANGED_NOT_LINTED 'git ls-files --others --exclude-standard' 'yarn run' 'pnpm run' 'npm run'; do
    grep -qF -- "$tok" "$NL" 2>/dev/null && ok "node-ts lint guide: $tok" || fail "node-ts lint guide lacks: $tok"
  done
  grep -qE '^\| *\[lint\.md\]\([^)]*\) *\|[^|]*runner[^|]*\|[^|]*\|[^|]+\|$' "$NI" && ok "node-ts pack index: lint.md row, read by runner" || fail "node-ts pack index has no lint.md row read by runner"
  grep -qF '](./conventions.md)' "$NI" && ok "node-ts pack index lists its conventions rule" || fail "node-ts pack index does not list its conventions rule"
else
  pskip "node-ts conventions rule, lint guide and index" node-ts
fi
if pack_on browser; then
  grep -qE 'as any|\btsc\b' "$(pf browser rules/packs/browser/verification.md)" && fail "browser verification rule still has TypeScript specifics (as any, tsc): they are node-ts's" || ok "browser verification rule has no TypeScript specifics"
else
  pskip "browser verification rule has no TypeScript specifics" browser
fi
# react and nextjs (Task 7): core names no React or Next.js API; the specifics are the react and nextjs packs'.
# Exempt: hook defaults (hooks/) and the labelled examples (skills/find-skills/, guides/adversarial-review.md).
core_files() { # the harness-owned core files: the repo's core/, or an install's manifest entries outside the packs
  if [ "$H" = "$ROOT/core" ]; then (cd "$H" && find . -type f | sed 's|^\./||')
  else grep -vE '^(#|version |source |packs( |$))' "$PACK_MANIFEST" 2>/dev/null | awk '{print $2}'; fi \
    | grep -vE '^((rules|guides|scripts)/packs/|scripts/eslint-summary\.cjs$)'
}
PK_BAD=$(core_files | grep -vE '^(hooks/|skills/find-skills/|guides/adversarial-review\.md$|scripts/harness-check\.sh$)' \
  | while IFS= read -r f; do [ -f "$H/$f" ] && grep -qE 'router\.push|window\.next|__REACT_DEVTOOLS_GLOBAL_HOOK__|nextjs\.org|FC<SVGProps' "$H/$f" && printf ' %s' "$f"; done)
[ -z "$PK_BAD" ] && ok "core names no router.push, window.next, __REACT_DEVTOOLS_GLOBAL_HOOK__, nextjs.org or FC<SVGProps> (they are the react and nextjs packs')" || fail "core still names React/Next.js APIs:$PK_BAD"
PK_BAD=$(core_files | grep -E '^rules/' | while IFS= read -r f; do [ -f "$H/$f" ] && grep -qwE 'React|Next\.js' "$H/$f" && printf ' %s' "$f"; done)
[ -z "$PK_BAD" ] && ok "core rules say React and Next.js nowhere" || fail "core rules still say React or Next.js:$PK_BAD"
# R11 (2026-12-02): heavy imports apply to any web bundle, so the item is the core reviewer's generic checklist
sed -n '/^4\. \*\*Checklist/,/^5\. /p' "$H/agents/reviewer.md" | grep -qF '**Heavy imports**: rarely used modals and SDKs are code-split' && ok "reviewer.md generic checklist: Heavy imports" || fail "reviewer.md generic checklist lacks Heavy imports"
grep -qF '## Exported helpers get a doc comment' "$H/rules/code-conventions.md" && ok "code-conventions.md: neutral doc-comment rule (owner, 2026-12-03)" || fail "code-conventions.md lacks the neutral doc-comment rule"
# R12 (2026-12-02): global CSS collisions apply to any project that loads global CSS, so the item is core reviewer's too
sed -n '/^4\. \*\*Checklist/,/^5\. /p' "$H/agents/reviewer.md" | grep -qF '**Global CSS collisions**: when the project loads global CSS' && ok "reviewer.md generic checklist: Global CSS collisions" || fail "reviewer.md generic checklist lacks Global CSS collisions"
sed -n '/^4\. \*\*Checklist/,/^5\. /p' "$H/agents/reviewer.md" | grep -qF '**Third-party scripts**: every script tag carries an explicit loading strategy' && ok "reviewer.md generic checklist: Third-party scripts (owner, 2026-12-03)" || fail "reviewer.md generic checklist lacks Third-party scripts"
# Neutral wording (2026-12-02): two verification rules can apply now, so "per verification.md" names which; § 3's
# Lighthouse is an example or the gate's default, not the only measurement there is.
bare_per_verification() { # bare_per_verification <file>...: the basename of each that says "per verification.md", a line wrap included
  local f; for f in "$@"; do [ -f "$f" ] && tr '\n' ' ' < "$f" | grep -qE '(^|[^[:alnum:]])per[[:space:]]+`?verification\.md`?' && basename "$f"; done; return 0
}
PK_BAD=$( { bare_per_verification $(find "$H/agents" "$H/rules" "$H/guides" "$H/templates" "$H/commands" -type f 2>/dev/null); pack_on browser && bare_per_verification "$(pf browser guides/packs/browser/testing.md)"; } | paste -sd' ')
[ -z "$PK_BAD" ] && ok "no bare 'per verification.md' (it names the surface's or the browser rule)" || fail "bare 'per verification.md' in: $PK_BAD"
PI=$(mktemp -d); printf 'steps in order (per\n   `verification.md`). Then\n' > "$PI/w.md"; printf 'the build per\n  [`verification.md`](../x/verification.md).\n' > "$PI/l.md"
[ "$(bare_per_verification "$PI/w.md" "$PI/l.md")" = w.md ] && ok "bare_per_verification fixture: a 'per' wrapped onto the next line is caught; a linked rule is not" || fail "bare_per_verification fixture: got '$(bare_per_verification "$PI/w.md" "$PI/l.md" | paste -sd' ')'"
rm -rf "$PI"
PK_BAD=$(sed -n '/^## 3\. /,/^## 4\. /p' "$H/rules/multi-session.md" | grep -F Lighthouse | grep -vE 'e\.g\.|default')
[ -z "$PK_BAD" ] && ok "multi-session.md § 3 names Lighthouse only as an example or the gate's default" || fail "multi-session.md § 3 names Lighthouse unlabelled: $PK_BAD"
icon_rule_in() { grep -qE '^#+ Icons?\b|FC<SVGProps|<[A-Z][A-Za-z0-9]*Icon\b' "$1"; } # icon_rule_in <file>: does it carry the react pack's icon rule?
icon_rule_in "$H/rules/code-conventions.md" && fail "core code-conventions.md still has the icon rule (it is the react pack's)" || ok "core code-conventions.md has no icon rule"
PI=$(mktemp -d); printf 'A favicon, a lexicon, iconography.\n' > "$PI/n.md"; printf '## Icons\n\nUse `<CloseIcon />`.\n' > "$PI/y.md"
{ ! icon_rule_in "$PI/n.md" && icon_rule_in "$PI/y.md"; } && ok "icon_rule_in fixture: favicon/lexicon are not the icon rule; ## Icons is" || fail "icon_rule_in fixture: favicon/lexicon flagged, or ## Icons missed"
rm -rf "$PI"
if pack_on react; then
  RC_=$(pf react rules/packs/react/conventions.md); RV=$(pf react rules/packs/react/verification.md); RR=$(pf react guides/packs/react/review.md); RI=$(pf react rules/packs/react/index.md)
  for f in "$RC_" "$RV"; do
    { [ -f "$f" ] && [ "$(paths_of "$f")" = '**/*.{tsx,jsx}' ]; } && ok "react rule $(basename "$f") exists with the paths: glob **/*.{tsx,jsx}" || fail "react rule $(basename "$f") missing, or its paths: are not **/*.{tsx,jsx}"
  done
  for tok in 'FC<SVGProps<SVGSVGElement>>' 'currentColor' 'aria-hidden="true" focusable="false"' '{...props}' 'text glyph' 'reference icon'; do
    grep -qF -- "$tok" "$RC_" 2>/dev/null && ok "react conventions rule: $tok" || fail "react conventions rule lacks: $tok"
  done
  for tok in '__REACT_DEVTOOLS_GLOBAL_HOOK__' 'el.__ssr = 1' '#418' 'React 19.2' 'positive control' 'duplicate keys' 'duplicate-key error' 'useAgents()'; do
    grep -qF -- "$tok" "$RV" 2>/dev/null && ok "react verification rule: $tok" || fail "react verification rule lacks: $tok"
  done
  for tok in 'Re-render traps' 'dependency arrays' 'State discipline' 'Hydration safety'; do
    grep -qF -- "$tok" "$RR" 2>/dev/null && ok "react review guide: $tok" || fail "react review guide lacks: $tok"
  done
  for tok in 'Heavy imports' 'Global CSS collisions' 'Third-party scripts'; do
    grep -qF "$tok" "$RR" && fail "react review guide still has $tok (it is core reviewer's: not React-specific)" || ok "react review guide leaves $tok to the core reviewer"
  done
  grep -qE '^\| *\[review\.md\]\([^)]*\) *\|[^|]*reviewer[^|]*\|[^|]*\|[^|]+\|$' "$RI" && ok "react pack index: review.md row, read by reviewer" || fail "react pack index has no review.md row read by reviewer"
  { grep -qF '](./conventions.md)' "$RI" && grep -qF '](./verification.md)' "$RI"; } && ok "react pack index lists its conventions and verification rules" || fail "react pack index does not list its conventions and verification rules"
else
  pskip "react conventions and verification rules, review guide and index" react
fi
if pack_on nextjs; then
  NX=$(pf nextjs rules/packs/nextjs/nextjs.md); NXI=$(pf nextjs rules/packs/nextjs/index.md)
  { [ -f "$NX" ] && paths_of "$NX" | grep -qxF '**/*.{ts,tsx,js,jsx}' && paths_of "$NX" | grep -qxF 'next.config.*'; } && ok "nextjs rule exists with the paths: globs **/*.{ts,tsx,js,jsx} and next.config.*" || fail "nextjs rule missing, or its paths: lack **/*.{ts,tsx,js,jsx} / next.config.*"
  for tok in '`.next/`' "typeof window.next !== 'undefined'" "router.push('/checkout')" 'Data fetching placement' 'version precedence' 'Pristine SSR'; do
    grep -qF -- "$tok" "$NX" 2>/dev/null && ok "nextjs rule: $tok" || fail "nextjs rule lacks: $tok"
  done
  # R13 (2026-12-02): the source (the old repro-driver step 4) says a server-side setting *can override* the cookie, not that it wins
  NXT=$(tr -s '\n ' '  ' < "$NX")   # one line, single spaces: a phrase may wrap
  { printf '%s' "$NXT" | grep -qF 'can override the one a cookie forces' && ! printf '%s' "$NXT" | grep -qF 'wins over the cookie'; } && ok "nextjs rule: the server's setting can override the cookie's (as sourced), not 'wins over' it" || fail "nextjs rule overstates SSR version precedence ('wins over the cookie') or lacks 'can override the one a cookie forces'"
  # 2026-12-17: the index named one project's major and router (docs/15/pages/), and an App Router project
  # was sent to the Pages Router docs. It takes both from project.md § Stack, names neither, and does not grow.
  NXIT=$(tr -s '\n ' '  ' < "$NXI"); NXIB=$(wc -c < "$NXI"); NXIB=${NXIB// /}
  { sed -n '/^---$/,/^---$/p' "$NXI" | grep -qxF 'load: always' && printf '%s' "$NXIT" | grep -qF 'https://nextjs.org/docs/<major>/app/' \
    && printf '%s' "$NXIT" | grep -qF '/<major>/pages/' && printf '%s' "$NXIT" | grep -qF '`project.md` § Stack'; } \
    && ok "nextjs pack index (load: always): the versioned docs URL for the major and router of project.md § Stack" || fail "nextjs pack index lacks the docs URL taken from project.md § Stack (<major>, app or pages)"
  printf '%s' "$NXIT" | grep -qE 'nextjs\.org/docs/[0-9]|[0-9]+\.x\b' && fail "nextjs pack index still names a Next.js major of its own" || ok "nextjs pack index names no Next.js major of its own"
  [ "$NXIB" -le 939 ] && ok "nextjs pack index is $NXIB bytes, not above its 939 before 2026-12-17" || fail "nextjs pack index grew to $NXIB bytes (939 before 2026-12-17)"
  grep -qF '](./nextjs.md)' "$NXI" && ok "nextjs pack index lists its rule" || fail "nextjs pack index does not list its rule"
else
  pskip "nextjs rule and index" nextjs
fi
if pack_on browser; then
  PK_BAD=$(grep -lwiE 'react|next\.js|useAgents|window\.next|router\.push' "$(pf browser rules/packs/browser/verification.md)" "$(pf browser guides/packs/browser/testing.md)" 2>/dev/null | xargs -r -n1 basename | paste -sd' ')
  [ -z "$PK_BAD" ] && ok "the browser pack names no React or Next.js specifics" || fail "the browser pack still names React or Next.js specifics: $PK_BAD"
else
  pskip "the browser pack names no React or Next.js specifics" browser
fi
# Pack guides need a reader: a role a pack index names as a consumer is told to read it (a testing guide is found by surface).
for a in runner reviewer; do
  grep -qF "every guide your packs' indexes" "$H/agents/$a.md" && ok "$a.md reads the guides its packs' indexes list for it" || fail "$a.md never reads the guides its packs' indexes list for it"
done
pack_consumer_lint() { # pack_consumer_lint <H> <index>...: a PASS/FAIL line per consumer the pack indexes name
  local h="$1"; shift
  awk -F'|' -v OFS='\t' '/^\| *\[/{ s=$4; gsub(/^ +| +$/,"",s); k=split($3,a,","); for(i=1;i<=k;i++){ r=a[i]; gsub(/^ +| +$|`/,"",r); print r, (s==""?"-":s) } }' "$@" 2>/dev/null \
    | sort -u | while IFS=$'\t' read -r r s; do
    if [ ! -f "$h/agents/$r.md" ]; then   # a command or the main session reads its index rows itself; any other name is a typo
      if [ "$r" = "main session" ] || { [ "${r#/}" != "$r" ] && [ -f "$h/commands/${r#/}.md" ]; }; then echo "  PASS  pack index consumer $r is a known non-agent consumer"
      else echo "  FAIL  pack index consumer $r is neither an agent, a command nor the main session"; fi
      continue
    fi
    if [ "$s" != - ]; then grep -qF 'testing guide for its surface' "$h/agents/$r.md" && echo "  PASS  pack index consumer $r finds its testing guide by surface" || echo "  FAIL  pack index consumer $r never finds its testing guide by surface"
    else grep -qF "every guide your packs' indexes" "$h/agents/$r.md" && echo "  PASS  pack index consumer $r reads the guides its packs' indexes list for it" || echo "  FAIL  pack index consumer $r is never told to read its pack guides"; fi
  done
}
PGR=$(for n in browser node-ts react nextjs; do pack_on "$n" && pf "$n" "rules/packs/$n/index.md" && echo; done | { mapfile -t IX; [ "${#IX[@]}" -gt 0 ] && pack_consumer_lint "$H" "${IX[@]}"; })
[ -n "$PGR" ] && printf '%s\n' "$PGR"; FAILS=$((FAILS + $(printf '%s\n' "$PGR" | grep -c '^  FAIL')))
PI=$(mktemp -d); printf '| Guide | Consumers | Surface | Main session reads it when… |\n|---|---|---|---|\n| [x.md](x.md) | reviewer, zz-nobody, main session, /research | | x |\n' > "$PI/index.md"
mkdir -p "$PI/h/agents" "$PI/h/commands"; printf "Read every guide your packs' indexes list for you.\n" > "$PI/h/agents/reviewer.md"; : > "$PI/h/commands/research.md"   # its own tree: a local edit to the real reviewer.md must not fail the fixture
PC=$(pack_consumer_lint "$PI/h" "$PI/index.md")
{ printf '%s\n' "$PC" | grep -qxF '  FAIL  pack index consumer zz-nobody is neither an agent, a command nor the main session' && [ "$(printf '%s\n' "$PC" | grep -c '^  FAIL')" = 1 ]; } \
  && ok "pack_consumer_lint fixture: an unknown consumer fails; an agent, a command and the main session pass" || fail "pack_consumer_lint fixture: got: $(printf '%s' "$PC" | tr '\n' ';')"
rm -rf "$PI"
if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]; then
  # static checks over packs/
  PK_BAD=""
  for d in "$ROOT"/packs/*/; do
    n=$(basename "$d"); ix="$d/rules/packs/$n/index.md"
    { [ -f "$ix" ] && grep -qxF 'load: always' "$ix"; } || PK_BAD="$PK_BAD $n"
  done
  [ -z "$PK_BAD" ] && ok "every pack has rules/packs/<name>/index.md with load: always" || fail "pack index missing or not load: always:$PK_BAD"
  PK_BAD=""
  for d in "$ROOT"/packs/*/; do
    n=$(basename "$d"); grep -qF '| Guide | Consumers | Surface | Main session reads it when… |' "$d/rules/packs/$n/index.md" 2>/dev/null || PK_BAD="$PK_BAD $n"
  done
  [ -z "$PK_BAD" ] && ok "every pack index has the Guide | Consumers | Surface table header" || fail "pack index without the table header:$PK_BAD"
  requires_lint() { # requires_lint <packs dir>: prints " <pack>-><name>" per requires line naming no pack
    local r q
    for r in "$1"/*/requires; do
      [ -e "$r" ] || continue
      while IFS= read -r q || [ -n "$q" ]; do [ -z "$q" ] || [ -d "$1/$q" ] || printf ' %s->%s' "$(basename "$(dirname "$r")")" "$q"; done < "$r"
    done
  }
  PK_BAD=$(requires_lint "$ROOT/packs")
  [ -z "$PK_BAD" ] && ok "every requires line names a known pack" || fail "requires names an unknown pack:$PK_BAD"
  PR=$(mktemp -d); mkdir -p "$PR/a" "$PR/b"; printf 'b\nzz' > "$PR/a/requires"   # last line without a newline
  [ "$(requires_lint "$PR")" = ' a->zz' ] && ok "requires_lint fixture: a last line without a newline is read" || fail "requires_lint fixture: got '$(requires_lint "$PR")'"
  rm -rf "$PR"
  PK_BAD=""
  for g in $(cd "$ROOT/packs" && find . -path './*/guides/*' -name '*.md' | sort); do
    n=${g#./}; n=${n%%/*}; grep -qF "$(basename "$g")" "$ROOT/packs/$n/rules/packs/$n/index.md" 2>/dev/null || PK_BAD="$PK_BAD ${g#./}"
  done
  [ -z "$PK_BAD" ] && ok "every pack guide is listed in its pack index" || fail "pack guides missing from their pack index:$PK_BAD"
  PK_HIT=$(grep -rlE '(rules|guides|scripts)/packs/(browser|node-ts|react|nextjs)/' "$ROOT/core" 2>/dev/null | grep -vxF "$ROOT/core/scripts/harness-check.sh")
  [ -z "$PK_HIT" ] && ok "no core file names a specific pack's path" || fail "core files name a specific pack's path: $PK_HIT"
  PK_HIT=$(grep -rlF 'eslint-summary' "$ROOT/core" 2>/dev/null | grep -vxF -e "$ROOT/core/scripts/harness-check.sh" -e "$ROOT/core/guides/harness-maintenance.md")
  [ -z "$PK_HIT" ] && ok "core names eslint-summary nowhere but harness-maintenance.md § Packs and harness-check (the script is node-ts's)" || fail "core files name eslint-summary: $PK_HIT"
  # pack lists are compared across bash and node (doctor: known_packs vs selected_packs), so bash sorts them by byte, as JS does
  grep -E '^known_packs\(\)' "$ROOT/install.sh" | grep -qF '| LC_ALL=C sort |' && ok "install.sh known_packs sorts with LC_ALL=C sort (byte order, like selected_packs' JS sort)" || fail "install.sh known_packs sorts with the locale's sort, selected_packs with JS's: doctor compares them"
  # seed_packs <repo> <json value>: a project.md from the template with "packs" set, before the install
  seed_packs() { mkdir -p "$1/.claude"; sed "s|\"packs\": null|\"packs\": $2|" "$ROOT/project-template/project.md" > "$1/.claude/project.md"; }
  PK=$(mktemp -d); git -C "$PK" init -q; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  { grep -qxF 'packs browser nextjs node-ts react' "$PK/.claude/.harness-manifest" && [ -f "$PK/.claude/rules/packs/nextjs/index.md" ]; } && ok "install, no project.md: all packs installed" || fail "install, no project.md: all packs not installed"
  { find "$PK/.claude" -name requires | grep -q .; } && fail "install: requires files were installed" || ok "install: requires files are never installed"
  # pack markdown is link-checked where it lands: § 4's dead_links over an all-packs install, with a positive control
  DEAD=$(dead_links "$PK/.claude")
  [ -z "$DEAD" ] && ok "install, all packs: no dead relative links in core or pack markdown" || { fail "install, all packs: dead relative links:"; echo "$DEAD" | sed 's/^/         /'; }
  printf '\n[x](../../../rules/zz-nope.md)\n' >> "$PK/.claude/guides/packs/browser/testing.md"
  [ "$(dead_links "$PK/.claude")" = './guides/packs/browser/testing.md -> ../../../rules/zz-nope.md' ] && ok "dead_links fixture: a broken ../../../rules/ link in a pack guide is caught" || fail "dead_links fixture: got '$(dead_links "$PK/.claude")'"
  CL=$(class_lint "$PK/.claude"); [ -z "$CL" ] && ok "install, all packs: every core and pack rule has exactly one valid class" || { FAILS=$((FAILS + $(printf '%s\n' "$CL" | grep -c FAIL))); printf '%s\n' "$CL"; }
  # § 5e's guide lints where pack guides land; a guide named review.md must not count code-review.md as its consumer
  ST=$(stale_lint "$PK/.claude"); [ -z "$ST" ] && ok "install, all packs: no reference to any guide by a non-guides/ path" || { FAILS=$((FAILS + $(printf '%s\n' "$ST" | grep -c FAIL))); printf '%s\n' "$ST"; }
  GL=$(guide_lint "$PK/.claude"); printf '%s\n' "$GL" | grep -q '^  FAIL' && { FAILS=$((FAILS + $(printf '%s\n' "$GL" | grep -c '^  FAIL'))); printf '%s\n' "$GL" | grep '^  FAIL'; } || ok "install, all packs: every guide has a consumer"
  # two packs ship a same-named guide: the one without a row in its own pack's index has no consumer
  printf '# Review guide: node-ts\n' > "$PK/.claude/guides/packs/node-ts/review.md"
  guide_lint "$PK/.claude" | grep -qxF '  FAIL  guide guides/packs/node-ts/review.md has no consumer (nothing would ever load it)' && ok "guide_lint fixture: a pack guide named like another pack's (review.md) needs its own index row" || fail "guide_lint fixture: node-ts's review.md counted react's review.md row as its consumer"
  rm -f "$PK/.claude/guides/packs/node-ts/review.md"
  sed -i '/^| \[review\.md\]/d' "$PK/.claude/rules/packs/react/index.md"
  guide_lint "$PK/.claude" | grep -qxF '  FAIL  guide guides/packs/react/review.md has no consumer (nothing would ever load it)' && ok "guide_lint fixture: review.md without its index row has no consumer (code-review.md is not a match)" || fail "guide_lint fixture: review.md without its index row still counted a consumer"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '[]'; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  { [ ! -e "$PK/.claude/rules/packs" ] && [ "$(grep '^packs' "$PK/.claude/.harness-manifest")" = packs ]; } && ok 'install with "packs": []: core only' || fail 'install with "packs": []: not core only'
  [ ! -e "$PK/.claude/scripts/eslint-summary.cjs" ] && ok 'install with "packs": []: no eslint-summary.cjs' || fail 'install with "packs": []: eslint-summary.cjs installed without node-ts'
  bash "$ROOT/install.sh" --doctor "$PK" 2>&1 | grep -qxF '  packs: installed none · project.md none' && ok 'doctor with "packs": []: an empty selection prints none on both sides' || fail "doctor with \"packs\": []: no 'installed none · project.md none' line"   # grep -q ends doctor before its harness-check
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["node-ts"]'; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  { [ -f "$PK/.claude/rules/packs/node-ts/index.md" ] && [ ! -e "$PK/.claude/rules/packs/browser" ]; } && ok 'install with "packs": ["node-ts"]: only node-ts' || fail 'install with "packs": ["node-ts"]: wrong pack set'
  [ -x "$PK/.claude/scripts/eslint-summary.cjs" ] && ok 'install with "packs": ["node-ts"]: eslint-summary.cjs at .claude/scripts/, executable' || fail 'install with "packs": ["node-ts"]: no executable .claude/scripts/eslint-summary.cjs'
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["nope"]'; O=$(bash "$ROOT/install.sh" "$PK" 2>&1); RC=$?
  { [ "$RC" = 2 ] && printf '%s' "$O" | grep -qxF 'install: unknown pack "nope" (known: browser nextjs node-ts react)' && [ "$(find "$PK/.claude" -type f | wc -l)" = 1 ]; } && ok "install refuses an unknown pack" || fail "install did not refuse an unknown pack (rc=$RC): $O"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["nextjs"]'; O=$(bash "$ROOT/install.sh" "$PK" 2>&1); RC=$?
  { [ "$RC" = 2 ] && printf '%s' "$O" | grep -qxF 'install: pack "nextjs" requires "browser": add it to "packs" in .claude/project.md' && [ "$(find "$PK/.claude" -type f | wc -l)" = 1 ]; } && ok "install refuses a missing requirement" || fail "install did not refuse a missing requirement (rc=$RC): $O"
  rm -rf "$PK"
  PK=$(mktemp -d); PS=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["react"]'
  cp -r "$ROOT/install.sh" "$ROOT/core" "$ROOT/packs" "$ROOT/project-template" "$PS/"; printf 'node-ts' > "$PS/packs/react/requires"   # last line without a newline
  O=$(bash "$PS/install.sh" "$PK" 2>&1); RC=$?
  { [ "$RC" = 2 ] && printf '%s' "$O" | grep -qxF 'install: pack "react" requires "node-ts": add it to "packs" in .claude/project.md'; } && ok "install reads a requires last line without a newline" || fail "install missed a requires last line without a newline (rc=$RC): $O"
  rm -rf "$PK" "$PS"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" 'null'; sed -i 's|^  "shared_branches"|  "shared_branches" BROKEN|' "$PK/.claude/project.md"; O=$(bash "$ROOT/install.sh" "$PK" 2>&1)
  grep -qxF 'packs browser nextjs node-ts react' "$PK/.claude/.harness-manifest" 2>/dev/null && ok "install: bad JSON in the harness block → all packs" || fail "install: bad JSON in the harness block did not install all packs"
  PK_NP='  packs: the harness block in .claude/project.md did not parse → every pack'
  { printf '%s\n' "$O" | grep -qxF "$PK_NP" && bash "$ROOT/install.sh" --update "$PK" 2>&1 | grep -qxF "$PK_NP" && bash "$ROOT/install.sh" --doctor "$PK" 2>&1 | grep -qxF "$PK_NP"; } \
    && ok "install, --update and --doctor say when the harness block does not parse (→ every pack)" || fail "a harness block that does not parse is not reported in every mode: $(printf '%s\n' "$O" | grep 'packs:')"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; O=$(bash "$ROOT/install.sh" "$PK" 2>&1)
  printf '%s\n' "$O" | grep -qF 'did not parse' && fail "install: no project.md was reported as a harness block that did not parse" || ok "install: no project.md is not reported as a block that did not parse"
  rm -rf "$PK"
  PK=$(mktemp -d); PS=$(mktemp -d); git -C "$PK" init -q
  cp -r "$ROOT/install.sh" "$ROOT/core" "$ROOT/packs" "$ROOT/project-template" "$PS/"; mkdir -p "$PS/packs/react/rules/packs/node-ts"; : > "$PS/packs/react/rules/packs/node-ts/index.md"
  O=$(bash "$PS/install.sh" "$PK" 2>&1); RC=$?
  { [ "$RC" = 2 ] && printf '%s' "$O" | grep -qF 'install: rules/packs/node-ts/index.md is in both node-ts and react' && [ ! -e "$PK/.claude/.harness-manifest" ]; } && ok "install refuses a path two packs share" || fail "install did not refuse a shared pack path (rc=$RC): $O"
  rm -rf "$PK" "$PS"
  # R4 (review of install_set/selected_packs): null and a missing key mean all; a non-list is refused; duplicates collapse; no glob
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" 'null'; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  grep -qxF 'packs browser nextjs node-ts react' "$PK/.claude/.harness-manifest" 2>/dev/null && ok 'install with "packs": null in valid JSON: all packs' || fail 'install with "packs": null in valid JSON: not all packs'
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" null; sed -i 's/"packs": null/"zz": 1/' "$PK/.claude/project.md"; O=$(bash "$ROOT/install.sh" "$PK" 2>&1)
  grep -qxF 'packs browser nextjs node-ts react' "$PK/.claude/.harness-manifest" 2>/dev/null && ok 'install with no "packs" key in the block: all packs' || fail 'install with no "packs" key in the block: not all packs'
  printf '%s\n' "$O" | grep -qF 'did not parse' && fail 'install with no "packs" key: reported as a block that did not parse' || ok 'install with no "packs" key: not reported as a block that did not parse'
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '"react"'; O=$(bash "$ROOT/install.sh" "$PK" 2>&1); RC=$?
  { [ "$RC" = 2 ] && printf '%s' "$O" | grep -qxF 'install: "packs" in .claude/project.md must be a list of pack names' && [ "$(find "$PK/.claude" -type f | wc -l)" = 1 ]; } && ok 'install refuses a "packs" that is not a list' || fail "install did not refuse a non-list packs (rc=$RC): $O"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["node-ts","react","react"]'; O=$(bash "$ROOT/install.sh" "$PK" 2>&1); RC=$?
  { [ "$RC" = 0 ] && grep -qxF 'packs node-ts react' "$PK/.claude/.harness-manifest"; } && ok "install: duplicate pack names collapse" || fail "install: duplicate pack names not collapsed (rc=$RC): $O"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["*"]'; O=$(bash "$ROOT/install.sh" "$PK" 2>&1); RC=$?
  { [ "$RC" = 2 ] && printf '%s' "$O" | grep -qxF 'install: unknown pack "*" (known: browser nextjs node-ts react)'; } && ok 'install: a "*" pack name is not glob-expanded' || fail "install: a * pack name was expanded (rc=$RC): $O"
  rm -rf "$PK"
  # update / doctor follow the selection
  set_packs() { sed -i "s|\"packs\": [^,]*\$|\"packs\": $2|" "$1/.claude/project.md"; }
  PK=$(mktemp -d); git -C "$PK" init -q; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  printf 'my edit\n' >> "$PK/.claude/rules/packs/browser/index.md"; BH=$(sha256sum "$PK/.claude/rules/packs/browser/index.md" | cut -d' ' -f1)
  RT=$(for p in browser nextjs react; do (cd "$ROOT/packs/$p" && find . -type f ! -path ./requires | sed 's|^\./||'); done | grep -vxF rules/packs/browser/index.md | sort)   # the unedited files of the packs deselected below
  set_packs "$PK" '["node-ts"]'; O=$(bash "$ROOT/install.sh" --update "$PK" 2>&1)
  { [ ! -e "$PK/.claude/rules/packs/nextjs/index.md" ] && [ -f "$(ls -d "$PK"/.claude/.harness-retired/*/rules/packs/nextjs/index.md 2>/dev/null | head -1)" ] && [ -f "$PK/.claude/rules/packs/node-ts/index.md" ] && [ ! -e "$(ls -d "$PK"/.claude/.harness-retired/*/rules/packs/node-ts 2>/dev/null | head -1)" ] && printf '%s' "$O" | grep -q ", $(printf '%s\n' "$RT" | grep -c .) retired\$"; } && ok "update: deselecting a pack retires its unedited files, and only those" || fail "update: deselected pack's unedited file not retired: $O"
  PK_BAD=""   # per file: every unedited file of browser, nextjs, react is retired; every node-ts file stays
  for f in $RT; do { [ ! -e "$PK/.claude/$f" ] && ls "$PK"/.claude/.harness-retired/*/"$f" >/dev/null 2>&1; } || PK_BAD="$PK_BAD $f"; done
  for f in $(cd "$ROOT/packs/node-ts" && find . -type f ! -path ./requires | sed 's|^\./||'); do
    { [ -f "$PK/.claude/$f" ] && ! ls "$PK"/.claude/.harness-retired/*/"$f" >/dev/null 2>&1; } || PK_BAD="$PK_BAD node-ts:$f"
  done
  [ -z "$PK_BAD" ] && ok "update: each deselected pack's unedited file is retired, and no node-ts file is" || fail "update: wrong retire set:$PK_BAD"
  { [ -f "$PK/.claude/rules/packs/browser/index.md" ] && printf '%s' "$O" | grep -q 'kept: rules/packs/browser/index.md' && bash "$ROOT/install.sh" --doctor "$PK" 2>&1 | grep -qF 'rules/packs/browser/index.md'; } && ok "update: a deselected pack's edited file is kept" || fail "update: deselected pack's edited file not kept/listed: $O"
  set_packs "$PK" 'null'; O=$(bash "$ROOT/install.sh" --update "$PK" 2>&1)
  { [ -f "$PK/.claude/rules/packs/nextjs/index.md" ] && printf '%s' "$O" | grep -q ', 0 retired$' && [ "$(sha256sum "$PK/.claude/rules/packs/browser/index.md" | cut -d' ' -f1)" = "$BH" ] && [ ! -e "$PK/.claude/rules/packs/browser/index.md.harness-new" ]; } && ok "update: reselecting brings the pack back and keeps the edit" || fail "update: reselecting did not restore the pack or kept no edit: $O"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  sed -i '/^packs/d' "$PK/.claude/.harness-manifest"; O=$(bash "$ROOT/install.sh" --update "$PK" 2>&1); D=$(bash "$ROOT/install.sh" --doctor "$PK" 2>&1)
  { printf '%s' "$O" | grep -q ' 0 retired' && ! printf '%s' "$D" | grep -q 'new in core, not installed' && ! printf '%s' "$D" | grep -q 'packs changed'; } && ok "update: a pre-packs install changes nothing" || fail "update: a pre-packs install was changed: $O / $D"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1; set_packs "$PK" '["node-ts"]'
  D=$(bash "$ROOT/install.sh" --doctor "$PK" 2>&1)
  { printf '%s\n' "$D" | grep -qxF '  packs: installed browser nextjs node-ts react · project.md node-ts' && printf '%s\n' "$D" | grep -qxF '  packs changed: run install.sh --update'; } && ok "doctor: reports a packs mismatch" || fail "doctor: no packs mismatch lines: $D"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["node-ts"]'; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  D=$(bash "$ROOT/install.sh" --doctor "$PK" 2>&1)
  { printf '%s\n' "$D" | grep -qxF '  packs: installed node-ts · project.md node-ts' && ! printf '%s' "$D" | grep -q 'new in core, not installed'; } && ok 'doctor: an unselected pack'"'"'s files are not "new in core, not installed"' || fail "doctor: reported an unselected pack's files: $D"
  rm -rf "$PK"
  PK=$(mktemp -d); git -C "$PK" init -q; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1; MB=$(cat "$PK/.claude/.harness-manifest"); set_packs "$PK" '["nope"]'
  O=$(bash "$ROOT/install.sh" --update "$PK" 2>&1); RC=$?
  { [ "$RC" = 2 ] && printf '%s' "$O" | grep -qxF 'install: unknown pack "nope" (known: browser nextjs node-ts react)' && [ "$(cat "$PK/.claude/.harness-manifest")" = "$MB" ]; } && ok "update refuses an invalid selection before changing anything" || fail "update did not refuse an invalid selection (rc=$RC): $O"
  rm -rf "$PK"
  # Review Focus 5: a project guide index with no Surface column (every existing one) stays valid under § 5e's lints
  PK=$(mktemp -d); git -C "$PK" init -q; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1; mkdir -p "$PK/.claude/guides/project" "$PK/.claude/rules/project"
  printf '# API calls\n' > "$PK/.claude/guides/project/zz-api.md"
  printf -- '---\nload: always\n---\n# Project guides\n\n| Guide | Consumers | Main session reads it when… |\n|---|---|---|\n| [zz-api.md](../../guides/project/zz-api.md) | coder | calling the API |\n' > "$PK/.claude/rules/project/guides-index.md"
  GL=$(guide_lint "$PK/.claude"); O="$GL$(class_lint "$PK/.claude")$(stale_lint "$PK/.claude")"
  { ! printf '%s\n' "$O" | grep -q FAIL && printf '%s\n' "$GL" | grep -qxF '  PASS  project guide zz-api.md is in guides-index.md' && printf '%s\n' "$GL" | grep -qxF '  PASS  guide guides/packs/browser/testing.md has a consumer'; } \
    && ok "install: a guides-index.md with no Surface column passes § 5e; the browser testing guide has a consumer" || fail "install: § 5e lints on an install with an old guides-index.md: $(printf '%s\n' "$O" | grep -v PASS)"
  rm -rf "$PK"
  # Acceptance 2 (design § Acceptance): with "packs": ["node-ts"], no installed file names chrome-devtools, React or
  # Next.js except the harness's own Chrome use and labelled examples. Allowed: agent tools: lines, designer.md, the
  # shared Chrome profile (chrome-devtools in multi-session.md, research-lead.md, thoroughness.md's knob reasons,
  # research-workflow.md, ai-workflow.md's tool-boundary header), CLAUDE.md's prerequisites line, a line labelled
  # "e.g." or "for example" in agent-skills.md and web-reader.md, the pack catalogue (a line naming a pack in
  # backticks in harness-maintenance.md § Packs or project.md's "packs" key description),
  # project.md's browser-automation row, hooks/ (defaults), skills/find-skills/, guides/adversarial-review.md
  # (examples), and harness-check.sh, which names the terms to look for them.
  stack_leaks() { # stack_leaks <H>: "<file>:<line>: <text>" per hit outside the allowlist
    local h="$1" f
    (cd "$h" && find . -type f | sed 's|^\./||' | sort) | while IFS= read -r f; do
      case "$f" in hooks/*|skills/find-skills/*|guides/adversarial-review.md|agents/designer.md|scripts/harness-check.sh) continue ;; esac
      awk -v f="$f" '
        f == "guides/harness-maintenance.md" && /^## / { sec = ($0 == "## Packs") } # its § Packs: the pack catalogue
        f == "project.md" { if (/^- `packs`:/) sec = 1; else if (/^(- |#|$)/) sec = 0 } # project.md: the "packs" key description
        { t = $0
          if (f ~ /^agents\// && t ~ /^tools:/) next
          if ((f == "guides/agent-skills.md" || f == "agents/web-reader.md") && t ~ /e\.g\.|for example/) next   # their labelled examples
          if (sec && t ~ /`(browser|node-ts|react|nextjs)`/) next
          if (f == "CLAUDE.md" && t ~ /`chrome-devtools-mcp` \(Tester, repro-driver, designer\)/) next
          if (f == "project.md" && t ~ /^\| Browser automation \(chrome-devtools MCP\) \|/) next
          if (f ~ /^(rules\/multi-session|agents\/research-lead|guides\/thoroughness|guides\/research-workflow)\.md$/ || (f == "guides/ai-workflow.md" && t ~ /^\| Agent /)) gsub(/chrome-devtools/, "", t)
          if (t ~ /chrome-devtools|navigate_page|React|Next\.js|nextjs|router\.push|\.next\//) print f ":" FNR ": " substr($0, 1, 100) }' "$h/$f"
    done
  }
  PK=$(mktemp -d); git -C "$PK" init -q; seed_packs "$PK" '["node-ts"]'; bash "$ROOT/install.sh" "$PK" >/dev/null 2>&1
  SL=$(stack_leaks "$PK/.claude")
  [ -z "$SL" ] && ok 'Acceptance 2: with "packs": ["node-ts"], no installed file names chrome-devtools, React or Next.js outside the allowlist' || { fail 'Acceptance 2: stack terms leak into a ["node-ts"] install:'; printf '%s\n' "$SL" | sed 's/^/         /'; }
  printf 'Use React here.\n' >> "$PK/.claude/rules/git.md"; printf 'Call navigate_page.\n' >> "$PK/.claude/agents/tester.md"; printf 'A React row.\n' >> "$PK/.claude/rules/multi-session.md"
  printf 'Before claiming done, e.g. drive it with navigate_page and check React hydration.\n' >> "$PK/.claude/rules/verification.md"; printf 'Use `react` hooks with React.\n' | tee -a "$PK/.claude/CLAUDE.md" >> "$PK/.claude/guides/harness-maintenance.md"   # an "e.g." outside the example files; a pack name outside § Packs (the guide's last section is not § Packs)
  [ "$(stack_leaks "$PK/.claude" | sed 's/:[0-9]*:.*//' | LC_ALL=C sort | paste -sd' ')" = 'CLAUDE.md agents/tester.md guides/harness-maintenance.md rules/git.md rules/multi-session.md rules/verification.md' ] && ok "Acceptance 2 positive control: React in a rule, navigate_page in an agent body, React next to the Chrome profile, an e.g. line in a core rule, a backticked pack in CLAUDE.md and outside harness-maintenance.md § Packs are caught" || fail "Acceptance 2 positive control: got '$(stack_leaks "$PK/.claude" | paste -sd';')'"
  rm -rf "$PK"
  # Acceptance 3: every valid combination installs and passes its own harness-check, with a SKIP line per absent pack.
  # Seven installs and seven runs (in parallel): opt-in.
  # Acceptance 4 (deselect and reselect round-trips without losing an edited file) is the update fixtures above:
  # "update: deselecting a pack retires its unedited files, and only those", "update: a deselected pack's edited
  # file is kept" and "update: reselecting brings the pack back and keeps the edit".
  if [ "${HARNESS_CHECK_COMBOS:-}" = 1 ]; then
    COMBOS=('[]' '["browser"]' '["node-ts"]' '["browser","node-ts"]' '["node-ts","react"]' '["browser","node-ts","react"]' '["browser","nextjs","node-ts","react"]')
    CB=$(mktemp -d)
    for i in "${!COMBOS[@]}"; do
      d="$CB/$i"; mkdir -p "$d/src"; git -C "$d" init -q; printf 'export const x = 1\n' > "$d/src/app.tsx"   # path-scoped rules need a file to match
      seed_packs "$d" "${COMBOS[$i]}"
      ( cd "$d" && bash "$ROOT/install.sh" "$d" > "$d.install" 2>&1 && CLAUDE_PROJECT_DIR="$d" HARNESS_CHECK_COMBOS= bash "$d/.claude/scripts/harness-check.sh" > "$d.out" 2>&1; echo $? > "$d.rc" ) &
    done
    # a TS-only repo (src/a.ts, no .tsx/.jsx) with no "packs" key, so every pack (Decision 7): the react rules match
    # no file, which must leave the default install green and name the pack and the remedy (2026-12-02 review)
    d="$CB/ts-only"; mkdir -p "$d/src"; git -C "$d" init -q; printf 'export const x = 1\n' > "$d/src/a.ts"
    seed_packs "$d" null; sed -i 's/"packs": null/"zz": 1/' "$d/.claude/project.md"
    ( cd "$d" && bash "$ROOT/install.sh" "$d" > "$d.install" 2>&1 && CLAUDE_PROJECT_DIR="$d" HARNESS_CHECK_COMBOS= bash "$d/.claude/scripts/harness-check.sh" > "$d.out" 2>&1; echo $? > "$d.rc" ) &
    wait
    d="$CB/ts-only"; PK_BAD=""
    for f in conventions verification; do
      grep -qxF "  SKIP  rules/packs/react/$f.md: paths: match no file (pack react may not apply here: narrow \"packs\" in .claude/project.md)" "$d.out" || PK_BAD="$PK_BAD no-skip:react/$f.md"
    done
    { [ "$(cat "$d.rc" 2>/dev/null)" = 0 ] && grep -qxF 'packs browser nextjs node-ts react' "$d/.claude/.harness-manifest" && [ -z "$PK_BAD" ]; } \
      && ok "Acceptance 3: a TS-only repo with no \"packs\" key installs every pack, its harness-check passes, the react rules' no-match names the pack" \
      || fail "Acceptance 3: TS-only repo, every pack: rc=$(cat "$d.rc" 2>/dev/null)$PK_BAD $(grep '^  FAIL' "$d.out" 2>/dev/null | head -5)"
    for i in "${!COMBOS[@]}"; do
      sel=${COMBOS[$i]}; d="$CB/$i"; PK_BAD=""
      for p in browser node-ts react nextjs; do
        if printf '%s' "$sel" | grep -qF "\"$p\""; then grep -qF "(pack $p not installed)" "$d.out" && PK_BAD="$PK_BAD skips-installed:$p"
          # src/app.tsx matches every pack glob: a selected pack's path-scoped rule that matches nothing is a broken
          # glob, not a pack that doesn't apply (2026-12-03, final review)
          for r in $(grep -l '^paths:' "$d/.claude/rules/packs/$p/"*.md 2>/dev/null); do
            grep -qF "  PASS  ${r#$d/.claude/}: paths: match" "$d.out" || PK_BAD="$PK_BAD no-match:${r#$d/.claude/}"
          done
        else grep -qE "^  SKIP  .+ \(pack $p not installed\)\$" "$d.out" || PK_BAD="$PK_BAD no-skip:$p"; fi
      done
      { [ "$(cat "$d.rc" 2>/dev/null)" = 0 ] && [ -z "$PK_BAD" ]; } && ok "Acceptance 3: packs $sel installs, its harness-check passes, a SKIP line per absent pack" \
        || fail "Acceptance 3: packs $sel: rc=$(cat "$d.rc" 2>/dev/null)$PK_BAD $(cat "$d.install" 2>/dev/null | grep '^install:' | head -2) $(grep '^  FAIL' "$d.out" 2>/dev/null | head -5)"
    done
    rm -rf "$CB"
  else
    echo "  SKIP  pack combinations (set HARNESS_CHECK_COMBOS=1)"
  fi
fi

echo "== 5m. Role context (2026-12-08) =="
# hooks/role-context.sh, registered as SubagentStart chunks 1-4, injects a role's files from
# hooks/role-context.json: whole files, first-fit into chunks of at most 9,000 UTF-8 bytes (header
# included); a file that fits no chunk is named for reading at the end of chunk 1, never cut.
RCS="$H/hooks/role-context.sh"; RCJ="$H/hooks/lib/role-context.cjs"; RCM="$H/hooks/role-context.json"
RC_HEAD='These harness files are already in your context (injected at dispatch). Do not Read them again.'
check "role-context.sh exists+executable" test -x "$RCS"
check "role-context.sh bash syntax" bash -n "$RCS"
check "hooks/lib/role-context.cjs exists" test -f "$RCJ"
check "role-context.json parses as an object" node -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit(m&&typeof m==="object"&&!Array.isArray(m)?0:1)' "$RCM"
node -e 'const s=require(process.argv[1]),want=[1,2,3,4].map(n=>"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/role-context.sh "+n);
  const gs=(s.hooks&&s.hooks.SubagentStart)||[],got=[];
  for (const g of gs) for (const h of g.hooks||[]) if (/role-context\.sh/.test(h.command||"")) got.push([g.matcher||"",h.type,h.command,gs.indexOf(g)]);
  const ok=got.length===4&&got.every((x,i)=>x[0]===""&&x[1]==="command"&&x[2]===want[i]&&x[3]===got[0][3]);process.exit(ok?0:1)' "$H/settings.json" \
  && ok "settings.json registers the four role-context.sh chunks under SubagentStart (one group, no matcher)" || fail "settings.json SubagentStart does not register exactly role-context.sh 1..4 in one group"
RCX=$(mktemp -d); mkdir -p "$RCX/.claude/hooks" "$RCX/.claude/rules/rc" "$RCX/.claude/rules/project" "$RCX/.claude/agents"
rcmap() { printf '%s' "$1" > "$RCX/.claude/hooks/role-context.json"; }   # rcmap <json>: the fixture map
RCOUT=""; RCRC=0
RCHOME=$HOME
rcrun() { RCOUT=$(printf '%s' "$2" | HOME="$RCHOME" CLAUDE_PROJECT_DIR="$RCX" bash "$RCS" "$1" 2>/dev/null); RCRC=$?; }   # rcrun <chunk> <stdin>; HOME is $RCHOME
rcin() { printf '{"session_id":"s","agent_id":"a1","agent_type":"%s","hook_event_name":"SubagentStart"}' "$1"; }
rctext() { printf '%s' "$RCOUT" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const j=JSON.parse(s).hookSpecificOutput;
  if(j.hookEventName!=="SubagentStart")throw 0;process.stdout.write(j.additionalContext)}catch{process.stdout.write("INVALID")}})'; }
rcplan() { CLAUDE_PROJECT_DIR="$RCX" node "$RCJ" --plan "$1" 2>/dev/null; }
rcfile() { # rcfile <rel under .claude/> <bytes> <heading>: "# <heading>" then x-lines, exactly <bytes> bytes
  node -e 'const [p,n,h]=process.argv.slice(1);let s="# "+h+"\n";while(s.length<Number(n))s+="x".repeat(79)+"\n";s=s.slice(0,Number(n)-1)+"\n";require("fs").writeFileSync(p,s)' "$RCX/.claude/$1" "$2" "$3"; }
rcall() { # rcall <agent>: runs chunks 1-4; RCT1..RCT4 their texts ("" when silent); RCBAD lists chunks that are invalid or over 9,000 bytes
  local n t; RCBAD=""
  for n in 1 2 3 4; do rcrun "$n" "$(rcin "$1")"; t=""; [ -n "$RCOUT" ] && t=$(rctext)
    printf -v "RCT$n" '%s' "$t"
    { [ "$RCRC" = 0 ] && [ "$t" != INVALID ] && [ "$(printf '%s' "$t" | wc -c)" -le 9000 ]; } || RCBAD="$RCBAD $n"
  done; }
rcone() { printf '%s\n%s\n%s\n%s\n' "$RCT1" "$RCT2" "$RCT3" "$RCT4" | grep -cxF -- "$1"; }   # rcone <line>: how many times it occurs across the four chunks
# two small files: one chunk, frontmatter stripped
printf -- '---\nload: always\n---\n# Alpha rule\nalpha body\n' > "$RCX/.claude/rules/rc/a.md"; printf '# Beta rule\nbeta body\n' > "$RCX/.claude/rules/rc/b.md"
rcmap '{"two":["rules/rc/a.md","rules/rc/b.md"]}'; rcall two
{ [ -z "$RCBAD" ] && [ -n "$RCT1" ] && [ "$(printf '%s\n' "$RCT1" | head -1)" = "$RC_HEAD" ]; } && ok "two small files: chunk 1 is valid SubagentStart JSON and starts with the header" || fail "two small files: chunk 1 invalid or no header: $(printf '%s' "$RCOUT" | head -c 200)"
{ printf '%s\n' "$RCT1" | grep -qxF '=== .claude/rules/rc/a.md ===' && printf '%s\n' "$RCT1" | grep -qxF '=== .claude/rules/rc/b.md ===' && [ "$(rcone '# Alpha rule')" = 1 ] && [ "$(rcone '# Beta rule')" = 1 ]; } \
  && ok "two small files: both separators, each first heading once" || fail "two small files: separators or headings wrong: $RCT1"
{ [ -n "$RCT1" ] && ! printf '%s\n' "$RCT1" | grep -qxF 'load: always'; } && ok "two small files: frontmatter stripped" || fail "two small files: no chunk 1, or frontmatter line 'load: always' was injected"
{ [ -n "$RCT1" ] && [ -z "$RCBAD" ] && [ -z "$RCT2$RCT3$RCT4" ]; } && ok "two small files: chunks 2-4 print nothing, exit 0" || fail "two small files: chunks 2-4 printed something"
# three files of 6,000 bytes: chunks 1, 2, 3
for i in 1 2 3; do rcfile "rules/rc/s$i.md" 6000 "Six $i"; done
rcmap '{"six":["rules/rc/s1.md","rules/rc/s2.md","rules/rc/s3.md"]}'; rcall six
[ "$(rcplan six | cut -f1,3 | paste -sd' ')" = "$(printf '1\t.claude/rules/rc/s1.md 2\t.claude/rules/rc/s2.md 3\t.claude/rules/rc/s3.md')" ] && ok "three 6,000-byte files land in chunks 1, 2, 3 (--plan)" || fail "three 6,000-byte files: --plan says $(rcplan six | paste -sd' ')"
{ [ -z "$RCBAD" ] && [ "$(rcone '# Six 1')$(rcone '# Six 2')$(rcone '# Six 3')" = 111 ] && [ -z "$RCT4" ]; } && ok "three 6,000-byte files: every chunk valid and ≤ 9,000 bytes, each heading once" || fail "three 6,000-byte files: bad chunks [$RCBAD] or headings $(rcone '# Six 1')$(rcone '# Six 2')$(rcone '# Six 3')"
# a glob expands sorted
rcmap '{"glob":["rules/rc/s*.md"]}'
[ "$(rcplan glob | cut -f3 | paste -sd' ')" = '.claude/rules/rc/s1.md .claude/rules/rc/s2.md .claude/rules/rc/s3.md' ] && ok "a * entry expands sorted" || fail "a * entry: $(rcplan glob | paste -sd' ')"
# five files of 8,000 bytes: four chunks, the fifth named for reading
for i in 1 2 3 4 5; do rcfile "rules/rc/e$i.md" 8000 "Eight $i"; done
rcmap '{"five":["rules/rc/e1.md","rules/rc/e2.md","rules/rc/e3.md","rules/rc/e4.md","rules/rc/e5.md"]}'; rcall five
[ "$(rcplan five | cut -f1 | paste -sd' ')" = '1 2 3 4 read' ] && ok "five 8,000-byte files: four chunks filled, the fifth is read (--plan)" || fail "five 8,000-byte files: --plan says $(rcplan five | cut -f1 | paste -sd' ')"
{ [ -z "$RCBAD" ] && [ "$(printf '%s' "$RCT1" | tail -1)" = 'Read .claude/rules/rc/e5.md before you start.' ] && [ "$(rcone '# Eight 5')" = 0 ]; } \
  && ok "five 8,000-byte files: chunks ≤ 9,000 bytes, chunk 1 ends with 'Read .claude/rules/rc/e5.md before you start.'" || fail "five 8,000-byte files: bad chunks [$RCBAD] or chunk 1 ends '$(printf '%s' "$RCT1" | tail -1)'"
# oversized files: named for reading, never cut (a non-ASCII file counts bytes, Review Focus 2)
rcfile rules/rc/big.md 9500 "Big rule"
node -e 'require("fs").writeFileSync(process.argv[1],"# Viet rule\n"+"ế".repeat(5000)+"\n")' "$RCX/.claude/rules/rc/viet.md"
rcmap '{"big":["rules/rc/big.md","rules/rc/viet.md","rules/rc/b.md"]}'; rcall big
[ "$(rcplan big | cut -f1,3 | paste -sd' ')" = "$(printf 'read\t.claude/rules/rc/big.md read\t.claude/rules/rc/viet.md 1\t.claude/rules/rc/b.md')" ] && ok "a 9,500-byte file and 5,000 'ế' (bytes, not characters) are read; a small file still injects" || fail "oversized: --plan says $(rcplan big | paste -sd' ')"
{ [ -z "$RCBAD" ] && [ "$(rcone '# Big rule')$(rcone '# Viet rule')" = 00 ] && ! printf '%s' "$RCT1$RCT2$RCT3$RCT4" | grep -q 'xxxxxxxxxx\|ếếếế' \
  && printf '%s\n' "$RCT1" | grep -qxF 'Read .claude/rules/rc/big.md before you start.' && printf '%s\n' "$RCT1" | grep -qxF 'Read .claude/rules/rc/viet.md before you start.'; } \
  && ok "oversized files: no part injected, each has its Read line" || fail "oversized files: cut or missing Read line: $(printf '%s' "$RCT1" | tail -3)"
# project-always and root-claude-md; a missing file is skipped
printf -- '---\nload: always\n---\n# Index\n' > "$RCX/.claude/rules/project/guides-index.md"
printf -- '---\nload: always\n---\n# AA\n' > "$RCX/.claude/rules/project/aa.md"; printf -- '---\r\nload: always\r\n---\r\n# ZZ\r\n' > "$RCX/.claude/rules/project/zz.md"
printf -- '---\npaths: ["**/*.ts"]\n---\n# Pathy\n' > "$RCX/.claude/rules/project/pathy.md"; printf '# Plain\nload: always\n' > "$RCX/.claude/rules/project/plain.md"
printf '# Root file\n' > "$RCX/CLAUDE.md"; printf '# Harness file\n' > "$RCX/.claude/CLAUDE.md"
rcmap '{"pa":["project-always"],"rt":["root-claude-md"],"ms":["rules/rc/nope.md","rules/rc/b.md"]}'
[ "$(rcplan pa | cut -f3 | paste -sd' ')" = '.claude/rules/project/guides-index.md .claude/rules/project/aa.md .claude/rules/project/zz.md' ] && ok "project-always: only load: always files (CRLF too), guides-index.md first, the rest sorted" || fail "project-always: --plan says $(rcplan pa | cut -f3 | paste -sd' ')"
# --project-always and --roles, for install.sh: what the word resolves to with no role mapping it; each role in map order with its entries
[ "$(CLAUDE_PROJECT_DIR="$RCX" node "$RCJ" --project-always 2>/dev/null </dev/null | paste -sd' ')" = "$(rcplan pa | cut -f3 | paste -sd' ')" ] \
  && ok "--project-always lists what the word resolves to, as --plan does" || fail "--project-always: '$(CLAUDE_PROJECT_DIR="$RCX" node "$RCJ" --project-always 2>&1 </dev/null | paste -sd' ')'"
[ "$(CLAUDE_PROJECT_DIR="$RCX" node "$RCJ" --roles 2>/dev/null </dev/null | paste -sd'|')" = "$(printf 'pa\tproject-always|rt\troot-claude-md|ms\trules/rc/nope.md\trules/rc/b.md')" ] \
  && ok "--roles prints each role in map order, its entries tab-separated" || fail "--roles: '$(CLAUDE_PROJECT_DIR="$RCX" node "$RCJ" --roles 2>&1 </dev/null | paste -sd'|')'"
rcall rt
{ [ "$(rcplan rt | cut -f1,3)" = "$(printf '1\tCLAUDE.md')" ] && printf '%s\n' "$RCT1" | grep -qxF '=== CLAUDE.md ===' && [ "$(rcone '# Root file')" = 1 ] && [ "$(rcone '# Harness file')" = 0 ]; } \
  && ok "root-claude-md injects the repo's CLAUDE.md, not .claude/CLAUDE.md" || fail "root-claude-md: $(rcplan rt | paste -sd' ') / $RCT1"
rcall ms
{ [ "$(rcplan ms | cut -f1,3 | paste -sd' ')" = "$(printf 'missing\t.claude/rules/rc/nope.md 1\t.claude/rules/rc/b.md')" ] && [ -z "$RCBAD" ] && ! printf '%s' "$RCT1" | grep -qF 'nope.md' && [ "$(rcone '# Beta rule')" = 1 ]; } \
  && ok "a missing file is 'missing' in --plan and silently skipped" || fail "missing file: $(rcplan ms | paste -sd' ') / $RCT1"
# a map entry that leaves .claude/ (a `..` segment, a glob under one, an absolute path) is skipped and logged once
printf '# Outside rule\n' > "$RCX/outside.md"
RCLOG="$RCX/.claude/logs/role-context.log"; RCL0=$(cat "$RCLOG" 2>/dev/null | wc -l)
rcmap "{\"esc\":[\"../outside.md\",\"../outs*.md\",\"$RCX/outside.md\",\"rules/rc/b.md\"]}"; rcall esc
{ [ -z "$RCBAD" ] && [ "$(rcone '# Outside rule')" = 0 ] && [ "$(rcone '# Beta rule')" = 1 ] && ! printf '%s' "$RCT1" | grep -qF 'outside.md' \
  && [ "$(cat "$RCLOG" 2>/dev/null | wc -l)" = $((RCL0 + 1)) ]; } \
  && ok "map entries with '..' or an absolute path are skipped, the rest injects, one log line" || fail "escaping map entries: Outside heading $(rcone '# Outside rule')×, log lines $RCL0 → $(cat "$RCLOG" 2>/dev/null | wc -l): $(printf '%s' "$RCT1" | head -c 300)"
# unclosed frontmatter and CRLF are injected byte-for-byte (Review Focus 3)
printf -- '---\nload: always\n# Open rule\nbody\n' > "$RCX/.claude/rules/rc/open.md"
printf '# Crlf rule\r\nline one\r\n---\r\nline two\r\n' > "$RCX/.claude/rules/rc/crlf.md"
printf -- '---\r\nload: always\r\n---\r\n# Crlf front\r\nkept\r\n' > "$RCX/.claude/rules/rc/crlffm.md"
rcmap '{"raw":["rules/rc/open.md","rules/rc/crlf.md","rules/rc/crlffm.md"]}'; rcrun 1 "$(rcin raw)"
printf '%s' "$RCOUT" | node -e 'const fs=require("fs"),d=process.argv[1];let s="";process.stdin.on("data",x=>s+=x).on("end",()=>{try{const t=JSON.parse(s).hookSpecificOutput.additionalContext,f=n=>fs.readFileSync(d+"/"+n,"utf8");
  process.exit(t.includes("=== .claude/rules/rc/open.md ===\n"+f("open.md"))&&t.includes("=== .claude/rules/rc/crlf.md ===\n"+f("crlf.md"))&&t.includes("=== .claude/rules/rc/crlffm.md ===\n# Crlf front\r\nkept\r\n")?0:1)}catch{process.exit(1)}})' "$RCX/.claude/rules/rc" \
  && ok "unclosed frontmatter and a CRLF file inject byte-for-byte; a closed CRLF frontmatter is stripped, CRLF kept" || fail "unclosed/CRLF files not injected byte-for-byte: $(printf '%s' "$RCOUT" | head -c 300)"
# stdin it does not expect: nothing, exit 0 (Review Focus 1)
rcmap '{"two":["rules/rc/a.md"]}'
for rin in '' 'not json' '{}' '{"agent_type":"pr-review-toolkit:code-reviewer"}' '{"agent_type":"Explore"}'; do
  rcrun 1 "$rin"; { [ -z "$RCOUT" ] && [ "$RCRC" = 0 ]; } && ok "stdin '${rin:-<empty>}': no output, exit 0" || fail "stdin '${rin:-<empty>}': rc=$RCRC out=$RCOUT"
done
rcmap '{"two":["rules/rc/a.md"]}'; rcrun 1 '{"agent_type":"general-purpose"}'
{ [ -z "$RCOUT" ] && [ "$RCRC" = 0 ]; } && ok "an unmapped agent_type gets nothing" || fail "an unmapped agent_type got: $RCOUT"
# an unreadable map: nothing, exit 0, one log line
RCLOG="$RCX/.claude/logs/role-context.log"; RCL0=$(cat "$RCLOG" 2>/dev/null | wc -l)
rcmap '{'; rcrun 1 "$(rcin two)"
{ [ -z "$RCOUT" ] && [ "$RCRC" = 0 ] && [ "$(cat "$RCLOG" 2>/dev/null | wc -l)" = $((RCL0 + 1)) ]; } && ok "an unreadable map: no output, exit 0, one line in .claude/logs/role-context.log" || fail "an unreadable map: rc=$RCRC out=$RCOUT log lines $RCL0 → $(cat "$RCLOG" 2>/dev/null | wc -l)"
# a role without Read is told to report the gap; an agent name with no file is assumed to have Read (Review Focus 5)
printf -- '---\nname: noread\ntools: WebFetch, WebSearch\n---\nbody\n' > "$RCX/.claude/agents/noread.md"
rcmap '{"noread":["rules/rc/big.md","rules/rc/b.md"],"ghost":["rules/rc/big.md"]}'; rcrun 1 "$(rcin noread)"; RCT1=$(rctext)
{ printf '%s\n' "$RCT1" | grep -qxF 'Role context missing: .claude/rules/rc/big.md. Put "role_context: missing" in your report.' && ! printf '%s' "$RCT1" | grep -qF 'Read .claude/rules/rc/big.md'; } \
  && ok "a role without Read gets the 'Role context missing: …' line, not a Read line" || fail "a role without Read: $(printf '%s' "$RCT1" | tail -2)"
rcrun 1 "$(rcin ghost)"; RCT1=$(rctext)
printf '%s\n' "$RCT1" | grep -qxF 'Read .claude/rules/rc/big.md before you start.' && ok "a mapped name with no agent file gets the Read line" || fail "a mapped name with no agent file: $RCT1"
# @imports in an injected file are not inlined: an existing target (relative to the importing file, or ~/)
# gets a Read line in chunk 1; a missing target, an email, an @token in backticks or a code fence, and a
# target that is itself injected get none; a role without Read names the targets in its missing line
mkdir -p "$RCX/home"; RCHOME="$RCX/home"
for f in AGENTS CODE FENCE; do printf '# %s file\n' "$f" > "$RCX/$f.md"; done; printf '# Mail file\n' > "$RCX/example.com"
printf '# Home file\n' > "$RCX/home/.rc-home.md"; printf '# Sub file\n' > "$RCX/.claude/rules/rc/sub.md"
printf '# Imp rule\nUse @sub.md here.\n' > "$RCX/.claude/rules/rc/imp.md"
printf '# Root file\nSee @AGENTS.md.\nNot @nobody, nor a@example.com, nor `@CODE.md`.\n```\n@FENCE.md\n```\nHome: @~/.rc-home.md and @.claude/rules/rc/imp.md\n' > "$RCX/CLAUDE.md"
rcmap '{"imp":["root-claude-md","rules/rc/imp.md"],"noread":["root-claude-md"]}'; rcall imp
{ [ -z "$RCBAD" ] && [ "$(printf '%s\n' "$RCT1" | grep -c '^Read ')" = 3 ] && printf '%s\n' "$RCT1" | grep -qxF 'Read AGENTS.md before you start.' \
  && printf '%s\n' "$RCT1" | grep -qxF 'Read ~/.rc-home.md before you start.' && printf '%s\n' "$RCT1" | grep -qxF 'Read .claude/rules/rc/sub.md before you start.' \
  && [ "$(rcone '# AGENTS file')" = 0 ] && [ "$(rcone '# Imp rule')" = 1 ]; } \
  && ok "@imports: existing targets (relative to the importing file, ~/) get a Read line; missing, email, backticks, fence and injected targets none" \
  || fail "@imports: chunk 1 Read lines: $(printf '%s\n' "$RCT1" | grep '^Read ' | paste -sd'|')"
rcrun 1 "$(rcin noread)"; RCT1=$(rctext)
printf '%s\n' "$RCT1" | grep -qxF 'Role context missing: AGENTS.md, ~/.rc-home.md, .claude/rules/rc/imp.md. Put "role_context: missing" in your report.' \
  && ok "@imports: a role without Read gets the targets in its 'Role context missing: …' line" || fail "@imports, role without Read: $(printf '%s' "$RCT1" | tail -1)"
RCHOME=$HOME
RCO=$(printf '%s' "$(rcin two)" | env PATH=/nonexistent CLAUDE_PROJECT_DIR="$RCX" "$(command -v bash)" "$RCS" 1 2>&1); RCRC=$?
{ [ -z "$RCO" ] && [ "$RCRC" = 0 ]; } && ok "role-context.sh without node: no output, exit 0" || fail "role-context.sh without node: rc=$RCRC out=$RCO"
RCN=$(mktemp -d); cp "$RCS" "$RCN/role-context.sh"
RCO=$(printf '%s' "$(rcin two)" | CLAUDE_PROJECT_DIR="$RCX" bash "$RCN/role-context.sh" 1 2>&1); RCRC=$?; rm -rf "$RCN"
{ [ -z "$RCO" ] && [ "$RCRC" = 0 ]; } && ok "role-context.sh with node but no lib/role-context.cjs: no output, exit 0" || fail "role-context.sh without its lib: rc=$RCRC out=$RCO"
# --room <path>: the largest body that file can have and still fit an empty chunk; install.sh warns above it
rm -f "$RCX/CLAUDE.md"; RCROOM=$(CLAUDE_PROJECT_DIR="$RCX" node "$RCJ" --room CLAUDE.md 2>/dev/null </dev/null)
case "$RCROOM" in [0-9]*) ;; *) RCROOM=0 ;; esac
rcmap '{"rt":["root-claude-md"]}'
rcfile ../CLAUDE.md "$RCROOM" Root
RCP1=$(rcplan rt | cut -f1)
rcfile ../CLAUDE.md "$((RCROOM + 1))" Root
RCP2=$(rcplan rt | cut -f1)
{ [ "$RCROOM" -gt 8000 ] && [ "$RCP1" = 1 ] && [ "$RCP2" = read ]; } && ok "--room CLAUDE.md ($RCROOM): a root CLAUDE.md of that many bytes injects, one more is read" || fail "--room CLAUDE.md said '$RCROOM'; --plan at that size '$RCP1', one more '$RCP2'"
printf '# No newline' > "$RCX/CLAUDE.md"
[ "$(CLAUDE_PROJECT_DIR="$RCX" node "$RCJ" --room CLAUDE.md 2>/dev/null </dev/null)" = "$((RCROOM - 1))" ] && ok "--room counts the extra byte a file without a final newline costs" || fail "--room for a CLAUDE.md without a final newline is not $((RCROOM - 1))"
rm -rf "$RCX"
if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]; then
  # Review Focus 4: an install whose settings.json already has someone's SubagentStart hook
  RCI=$(mktemp -d); git -C "$RCI" init -q; git -C "$RCI" config core.excludesFile /dev/null; bash "$ROOT/install.sh" "$RCI" >/dev/null 2>&1   # the machine's own ignores out (§ 2g)
  grep -qxF '.claude/logs/' "$RCI/.gitignore" 2>/dev/null && ok "install adds .claude/logs/ to .gitignore" || fail "install does not add .claude/logs/ to .gitignore"
  node -e 'const fs=require("fs"),p=process.argv[1],s=JSON.parse(fs.readFileSync(p,"utf8"));s.hooks.SubagentStart=[{hooks:[{type:"command",command:"./foreign-subagent.sh"}]}];fs.writeFileSync(p,JSON.stringify(s,null,2)+"\n")' "$RCI/.claude/settings.json"
  bash "$ROOT/install.sh" --update "$RCI" >/dev/null 2>&1
  node -e 'const s=require(process.argv[1]),c=[];for(const g of s.hooks.SubagentStart||[])for(const h of g.hooks)c.push(h.command);
    const rc=c.filter(x=>/role-context\.sh [1-4]$/.test(x));process.exit(c.includes("./foreign-subagent.sh")&&rc.length===4&&new Set(rc).size===4?0:1)' "$RCI/.claude/settings.json" \
    && ok "install --update keeps a foreign SubagentStart hook and adds the four chunks once" || fail "install --update: foreign SubagentStart hook lost or chunks not added once: $(node -e 'console.log(JSON.stringify(require(process.argv[1]).hooks.SubagentStart))' "$RCI/.claude/settings.json" 2>&1)"
  RCSB=$(sha256sum < "$RCI/.claude/settings.json"); bash "$ROOT/install.sh" --update "$RCI" >/dev/null 2>&1
  { [ "$(sha256sum < "$RCI/.claude/settings.json")" = "$RCSB" ] && grep -qF 'role-context.sh 4' "$RCI/.claude/settings.json"; } && ok "a second install --update changes nothing in settings.json" || fail "a second install --update changed settings.json"
  rm -rf "$RCI"
fi
if [ "$H" = "$ROOT/core" ] && [ -f "$ROOT/install.sh" ]; then
  # install, --update and --doctor warn about a file the hook cannot inject (Task 5, map-driven since Task 8a):
  # from --plan of every role in the installed map, a `read` row over the file's --room is too large (one
  # line per file, naming its roles in map order), one within it is crowded out (one line per role).
  # The shipped map maps no role to root-claude-md or project-always, so a fixture map drives these.
  RCI=$(mktemp -d); git -C "$RCI" init -q; mkdir -p "$RCI/.claude/rules/project"
  rcw() { # rcw <rel> <body bytes> <heading> [always]: "# <heading>" then x-lines, the body exactly <body bytes> bytes, after a load: always frontmatter when asked
    node -e 'const [p,n,h,a]=process.argv.slice(1);let s="# "+h+"\n";while(s.length<Number(n))s+="x".repeat(79)+"\n";s=s.slice(0,Number(n)-1)+"\n";require("fs").writeFileSync(p,(a?"---\nload: always\n---\n":"")+s)' "$RCI/$1" "$2" "$3" "${4:-}"; }
  rcroom() { CLAUDE_PROJECT_DIR="$RCI" node "$ROOT/core/hooks/lib/role-context.cjs" --room "$1" 2>/dev/null </dev/null || echo 0; }   # rcroom <rel>
  rcth() { printf '%d,%03d' $(($1 / 1000)) $(($1 % 1000)); }   # 8885 → 8,885
  RCIR=$(rcroom CLAUDE.md); RCIR=${RCIR:-0}
  rcw CLAUDE.md $((RCIR + 1)) Root; O=$(bash "$ROOT/install.sh" "$RCI" 2>&1)
  ! printf '%s\n' "$O" | grep -qF 'warning:' && ok "install, shipped map: a root CLAUDE.md over the room prints no warning (no shipped role injects it)" || fail "install, shipped map: a root CLAUDE.md of $((RCIR + 1)) bytes warned: $(printf '%s\n' "$O" | grep -F 'warning:')"
  printf '#!/usr/bin/env bash\necho "harness-check: stub"\n' > "$RCI/.claude/scripts/harness-check.sh"   # doctor's last step, not under test here
  # the fixture map: alpha and beta inject the root CLAUDE.md and project rules, gamma only the index
  printf '%s\n' '{"alpha":["rules/research-discipline.md","project-always","root-claude-md"],"beta":["project-always","root-claude-md"],"gamma":["rules/project/guides-index.md"]}' > "$RCI/.claude/hooks/role-context.json"
  rcw CLAUDE.md "$RCIR" Root; O=$(bash "$ROOT/install.sh" --update "$RCI" 2>&1)
  ! printf '%s\n' "$O" | grep -qF 'warning:' && ok "update: a root CLAUDE.md of $RCIR bytes (the room) prints no warning" || fail "update: a root CLAUDE.md of $RCIR bytes warned: $(printf '%s\n' "$O" | grep -F 'warning:')"
  rcw CLAUDE.md $((RCIR + 1)) Root
  RCW_ROOT="  warning: root CLAUDE.md is $((RCIR + 1)) characters, over the $(rcth "$RCIR") a hook can inject: alpha, beta are told to Read it instead. Split it, or move sections into rules/project/."
  O=$(bash "$ROOT/install.sh" --update "$RCI" 2>&1); D=$(bash "$ROOT/install.sh" --doctor "$RCI" 2>&1)
  { printf '%s\n' "$O" | grep -qxF "$RCW_ROOT" && [ "$(printf '%s\n' "$O" | grep -c 'warning:')" = 1 ] && printf '%s\n' "$D" | sed '/^--- harness-check:/q' | grep -qxF "$RCW_ROOT"; } \
    && ok "update and doctor (before harness-check): a root CLAUDE.md one byte over the room gets one root warning naming its roles" || fail "root CLAUDE.md over the room: want '$RCW_ROOT' once; update: $(printf '%s\n' "$O" | grep -F warning) doctor: $(printf '%s\n' "$D" | grep -F warning)"
  rcw CLAUDE.md 100 Root; rcw .claude/rules/project/big.md 9500 Big always
  RCW_BIG="  warning: .claude/rules/project/big.md is 9500 characters, over the $(rcth "$(rcroom .claude/rules/project/big.md)") a hook can inject: alpha, beta are told to Read it instead. Split it."
  O=$(bash "$ROOT/install.sh" --update "$RCI" 2>&1)
  { printf '%s\n' "$O" | grep -qxF "$RCW_BIG" && [ "$(printf '%s\n' "$O" | grep -c 'warning:')" = 1 ]; } && ok "update: a 9,500-byte load: always project rule gets one path warning naming its roles, alone" || fail "big project rule: want '$RCW_BIG'; got: $(printf '%s\n' "$O" | grep -F warning)"
  rm "$RCI/.claude/rules/project/big.md"; for i in 1 2 3 4 5; do rcw ".claude/rules/project/r$i.md" 8000 "R$i" always; done
  O=$(bash "$ROOT/install.sh" --update "$RCI" 2>&1)
  # which rules are crowded out depends on what precedes them (alpha: research-discipline.md first): --plan says
  rcleft() { CLAUDE_PROJECT_DIR="$RCI" node "$RCI/.claude/hooks/lib/role-context.cjs" --plan "$1" 2>/dev/null </dev/null | awk -F'\t' '$1=="read"{print $3}' | paste -sd, | sed 's/,/, /g'; }
  RCCA=$(rcleft alpha); RCCB=$(rcleft beta)
  RCW_CH="  warning: alpha's files need more than four chunks: $RCCA are left out and named for reading."
  RCW_CHB="  warning: beta's files need more than four chunks: $RCCB are left out and named for reading."
  { case "$RCCA" in *r4.md*r5.md) true;; *) false;; esac && [ "$RCCB" = .claude/rules/project/r5.md ] \
    && printf '%s\n' "$O" | grep -qxF "$RCW_CH" && printf '%s\n' "$O" | grep -qxF "$RCW_CHB" && [ "$(printf '%s\n' "$O" | grep -c 'warning:')" = 2 ]; } \
    && ok "update: each role needing five chunks gets its own chunks warning naming the files left out" || fail "five chunks: want '$RCW_CH' and '$RCW_CHB'; got: $(printf '%s\n' "$O" | grep -F warning)"
  RCRC=0; bash "$ROOT/install.sh" --update "$RCI" >/dev/null 2>&1 || RCRC=$?
  [ "$RCRC" = 0 ] && ok "update with warnings exits 0" || fail "update with warnings exits $RCRC"
  # doctor: helpers line (roles with the index but not project-always), Claude Code version line (fields compared as numbers: 2.1.99 < 2.1.271)
  RCW_HELP='  role context: web-reader, searcher, writer, runner, internal-reader receive rules/project/guides-index.md only (no other load: always project rule)'
  RCNOCL=$(printf '%s\n' "$PATH" | tr ':' '\n' | while read -r d; do [ -n "$d" ] && [ ! -x "$d/claude" ] && printf '%s:' "$d"; done); RCNOCL=${RCNOCL%:}
  RCB=$(mktemp -d)
  rcdoc() { # rcdoc <claude version | none>: doctor's output, with a stub claude printing that version, or no claude on PATH
    rm -f "$RCB/claude"; [ "$1" = none ] || printf '#!/bin/sh\necho "%s (Claude Code)"\n' "$1" > "$RCB/claude"; chmod +x "$RCB/claude" 2>/dev/null
    PATH="$RCB:$RCNOCL" bash "$ROOT/install.sh" --doctor "$RCI" 2>&1; }
  D=$(rcdoc none); printf '%s\n' "$D" | grep -qxF '  role context: gamma receive rules/project/guides-index.md only (no other load: always project rule)' \
    && ok "doctor, fixture map: the helpers line names the roles with the index but not project-always (gamma)" || fail "doctor, fixture map: no helpers line naming gamma: $(printf '%s\n' "$D" | grep -F 'role context:')"
  cp "$ROOT/core/hooks/role-context.json" "$RCI/.claude/hooks/role-context.json"   # the shipped map from here on
  D=$(rcdoc none); printf '%s\n' "$D" | grep -qxF "$RCW_HELP" && ok "doctor, shipped map: a load: always project rule other than the index → the helpers line" || fail "doctor: load: always rules r1-r5 but no helpers line: $D"
  rm -f "$RCI"/.claude/rules/project/r*.md; rcw .claude/rules/project/guides-index.md 50 Index always
  D=$(rcdoc none); ! printf '%s\n' "$D" | grep -qF 'role context:' && ok "doctor: only the index is load: always, no claude on PATH → no role context line" || fail "doctor: index only / no claude printed: $(printf '%s\n' "$D" | grep -F 'role context:')"
  for v in 2.1.200 2.1.99; do
    D=$(rcdoc "$v"); printf '%s\n' "$D" | grep -qxF "  role context: Claude Code $v ignores omitClaudeMd (needs 2.1.271): the saving is inactive" \
      && ok "doctor: Claude Code $v → the inactive line" || fail "doctor: Claude Code $v, no inactive line: $(printf '%s\n' "$D" | grep -F 'role context:')"
  done
  for v in 2.1.271 2.2.0 3.0.1; do
    D=$(rcdoc "$v"); ! printf '%s\n' "$D" | grep -qF 'omitClaudeMd' && ok "doctor: Claude Code $v → no inactive line" || fail "doctor: Claude Code $v printed: $(printf '%s\n' "$D" | grep -F omitClaudeMd)"
  done
  rm -rf "$RCI" "$RCB"
fi

# the helper agents go narrow (Task 4): no CLAUDE.md/rules of their own, the role's files injected
RC_GATHER='["rules/research-discipline.md","rules/packs/*/index.md","rules/project/guides-index.md"]'
RC_RUN='["rules/packs/*/index.md","rules/project/guides-index.md"]'
RC_MAX=$(sed -n 's/^const CHUNK_MAX = \([0-9]*\).*/\1/p' "$RCJ")
# "<agent>=<map entry>"; a sentence an audit marks moved is pinned below by a distinctive phrase
for ae in "web-reader=$RC_GATHER" "searcher=$RC_GATHER" "writer=$RC_GATHER" "runner=$RC_RUN" "internal-reader=$RC_GATHER"; do
  a=${ae%%=*}; RC_WANT=${ae#*=}
  check "$a.md frontmatter has omitClaudeMd: true" awk 'NR==1&&$0!="---"{exit 1} NR>1&&$0=="---"{exit f?0:1} $0=="omitClaudeMd: true"{f=1} END{if(!f)exit 1}' "$AG/$a.md"
  node -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit(JSON.stringify(m[process.argv[2]])===process.argv[3]?0:1)' "$RCM" "$a" "$RC_WANT" \
    && ok "role-context.json maps $a to $RC_WANT" || fail "role-context.json: $a is not mapped to $RC_WANT"
  node -e 'const t=require("fs").readFileSync(process.argv[1],"utf8").replace(/^---\n[\s\S]*?\n---\n/,"");
    const bad=t.split(/\n\s*\n/).flatMap(p=>p.replace(/\s*\n\s*/g," ").split(/(?<=[.!?])\s+/)).filter(x=>/research-discipline\.md|guides-index\.md|packs\/[^ ]*index\.md/.test(x)&&/\bRead\b/.test(x)&&!x.includes("=== <path> ==="));
    if(bad.length){console.log(bad.join(" | "));process.exit(1)}' "$AG/$a.md" >/dev/null \
    && ok "$a.md does not tell its role to Read what the map injects" || fail "$a.md tells its role to Read research-discipline.md, guides-index.md or a pack index, which the hook injects"
done
# the review and research agents load everything (Task 8a): narrowed, they found fewer defects in an
# acceptance replay of a past thorough review (2, 1, 1 distinct findings per round, against 5 for a
# full-loading control and 4, 3, 4 in the original run) and missed a major the control found. Narrow one
# again only after a replay that shows no loss (design § After the acceptance replay).
for a in adversarial-reviewer review-judge research-critic research-judge; do
  fm "$AG/$a.md" | grep -q '^omitClaudeMd:' && fail "$a.md has omitClaudeMd (a review or research agent loads everything)" || ok "$a.md has no omitClaudeMd"
  node -e 'process.exit(Object.prototype.hasOwnProperty.call(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")),process.argv[2])?1:0)' "$RCM" "$a" \
    && ok "role-context.json has no $a entry (native loading; an entry would load its rules twice)" || fail "role-context.json maps $a (it loads everything natively: the entry injects its rules twice)"
done
# moved sentences (audit.md, `moved` rows): each is pinned by a phrase in the agent file that now carries it
for ap in "runner:outlives the step" "searcher:absent at runtime" "writer:absent at runtime"; do
  grep -qF -- "${ap#*:}" "$AG/${ap%%:*}.md" && ok "${ap%%:*}.md carries the moved sentence '${ap#*:}'" || fail "${ap%%:*}.md lost the moved sentence '${ap#*:}'"
done
# web-reader has no Read tool: it gets the guides in its brief and the fallback names what is missing
grep -qF 'guides arrive in your brief' "$AG/web-reader.md" && ok "web-reader.md says its project guides arrive in the brief" || fail "web-reader.md no longer says its project guides arrive in the brief"
grep -qF 'role_context: missing' "$AG/web-reader.md" && ok "web-reader.md names role_context: missing for a failed injection" || fail "web-reader.md does not name role_context: missing"
# every mapped agent file says what to do when the hook did not run: Read a file it names whose
# `=== <path> ===` line is absent, or, for a role without Read, report role_context: missing
RC_FB='If you do not see a line `=== <path> ===` for a file named in this paragraph, Read that file before you start.'
RC_FB_NR='If you do not see a line `=== <path> ===` for a file named in this paragraph, put `role_context: missing` in your report.'
for a in $(node -e 'for(const k in JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")))console.log(k)' "$RCM"); do
  if fm "$AG/$a.md" | grep -E '^tools:' | grep -qw Read || ! fm "$AG/$a.md" | grep -qE '^tools:'; then RC_WANTFB=$RC_FB; else RC_WANTFB=$RC_FB_NR; fi
  tr '\n' ' ' < "$AG/$a.md" 2>/dev/null | grep -qF -- "$RC_WANTFB" && ok "$a.md has the fallback clause for a hook that did not run" || fail "$a.md lacks the fallback clause '$RC_WANTFB'"
done
# design § 5, generic: any agent with omitClaudeMd: true has a map entry, or it would start with no rules at all
RC_NARROW=""
for f in "$AG"/*.md; do
  fm "$f" | grep -qx 'omitClaudeMd: true' || continue
  node -e 'process.exit(Object.prototype.hasOwnProperty.call(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")),process.argv[2])?0:1)' "$RCM" "$(basename "$f" .md)" || RC_NARROW="$RC_NARROW $(basename "$f" .md)"
done
[ -z "$RC_NARROW" ] && ok "every agent with omitClaudeMd: true has a role-context.json entry" || fail "agents with omitClaudeMd: true and no role-context.json entry:$RC_NARROW"
# every literal core path in the map exists and fits an empty chunk: its body (what --plan counts) ≤ its --room
RCP=$(mktemp -d); mkdir -p "$RCP/.claude/hooks"
for d in "$H"/*/; do d=${d%/}; [ "$(basename "$d")" = hooks ] || ln -s "$d" "$RCP/.claude/$(basename "$d")"; done
node -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")),p=new Set();
  for(const k in m)for(const e of m[k])if(e!=="project-always"&&e!=="root-claude-md"&&!e.includes("*")&&!e.startsWith("rules/project/"))p.add(e);
  console.log(JSON.stringify({sz:[...p].sort()}))' "$RCM" > "$RCP/.claude/hooks/role-context.json"
RC_BAD=""
while IFS=$'\t' read -r w n p; do
  r=$(CLAUDE_PROJECT_DIR="$RCP" node "$RCJ" --room "$p" 2>/dev/null </dev/null)
  if [ "$w" = missing ]; then RC_BAD="$RC_BAD $p(missing)"
  elif ! [ "$n" -le "${r:-0}" ] 2>/dev/null; then RC_BAD="$RC_BAD $p($n bytes, room ${r:-?})"; fi
done < <(CLAUDE_PROJECT_DIR="$RCP" node "$RCJ" --plan sz 2>/dev/null </dev/null)
[ -s "$RCP/.claude/hooks/role-context.json" ] && [ -n "$(CLAUDE_PROJECT_DIR="$RCP" node "$RCJ" --plan sz 2>/dev/null </dev/null)" ] || RC_BAD="$RC_BAD (--plan printed nothing)"
rm -rf "$RCP"
[ -z "$RC_BAD" ] && ok "every literal core role-context.json path exists and is within its --room" || fail "role-context.json core paths missing or over their --room:$RC_BAD"
# the team peers receive their contract (Task 6): what a peer acts on moved from ai-workflow.md to
# guides/team-contract.md, injected at dispatch; inline (/planner, /feature-flow without --auto) a command Reads it
TC="$H/guides/team-contract.md"; WF="$H/guides/ai-workflow.md"; FF="$H/commands/feature-flow.md"
check "guides/team-contract.md exists" test -f "$TC"
TCB=$(wc -c < "$TC" 2>/dev/null || echo 0); TCB=${TCB// /}
{ [ -f "$TC" ] && [ "$TCB" -le 8500 ]; } && ok "team-contract.md is $TCB bytes, within its 8,500 ceiling" || fail "team-contract.md is missing or $TCB bytes, over its 8,500 ceiling"
for hd in 'Status block contract' 'Unit tests — conditional policy' 'Message shapes' 'Questions'; do
  grep -qxF "## $hd" "$TC" 2>/dev/null && ok "team-contract.md has '## $hd'" || fail "team-contract.md lacks '## $hd'"
  grep -qxE "#{2,3} $hd" "$WF" && fail "ai-workflow.md still has the heading '$hd' (it moved to team-contract.md)" || ok "ai-workflow.md has no '$hd' heading"
done
grep -qF '](./team-contract.md)' "$WF" && ok "ai-workflow.md links to team-contract.md" || fail "ai-workflow.md does not link to team-contract.md"
for a in coder tester reviewer planner; do
  node -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit(JSON.stringify(m[process.argv[2]])===JSON.stringify(["guides/team-contract.md"])?0:1)' "$RCM" "$a" \
    && ok "role-context.json maps $a to [\"guides/team-contract.md\"]" || fail "role-context.json: $a is not mapped to [\"guides/team-contract.md\"]"
  awk 'NR==1&&$0!="---"{exit 1} NR>1&&$0=="---"{exit} /^omitClaudeMd:/{f=1} END{exit f?0:1}' "$AG/$a.md" && fail "$a.md has omitClaudeMd (a team peer keeps the shared instructions)" || ok "$a.md has no omitClaudeMd"
  node -e 'const t=require("fs").readFileSync(process.argv[1],"utf8").replace(/^---\n[\s\S]*?\n---\n/,"");
    const bad=t.split(/\n\s*\n/).flatMap(p=>p.replace(/\s*\n\s*/g," ").split(/(?<=[.!?])\s+/)).filter(x=>/\bRead\b/.test(x)&&!x.includes("=== <path> ===")&&(/team-contract\.md/.test(x)||(/ai-workflow\.md/.test(x)&&/shared contract/.test(x))));
    if(bad.length){console.log(bad.join(" | "));process.exit(1)}' "$AG/$a.md" >/dev/null \
    && ok "$a.md is not told to Read ai-workflow.md for the shared contract, nor team-contract.md (injected)" || fail "$a.md still tells its role to Read ai-workflow.md for the shared contract, or team-contract.md, which the hook injects"
done
# the readiness agents receive their guide (readiness Task 3): mapped like the peers, loading everything;
# their files name the guide only in the fallback sentence, never as a Read of their own
for a in readiness test-prover; do
  node -e 'const t=require("fs").readFileSync(process.argv[1],"utf8").replace(/^---\n[\s\S]*?\n---\n/,"");
    const bad=t.split(/\n\s*\n/).flatMap(p=>p.replace(/\s*\n\s*/g," ").split(/(?<=[.!?])\s+/)).filter(x=>/\bRead\b/.test(x)&&!x.includes("=== <path> ===")&&/readiness\.md/.test(x));
    if(bad.length){console.log(bad.join(" | "));process.exit(1)}' "$AG/$a.md" >/dev/null 2>&1 && [ -f "$AG/$a.md" ] \
    && ok "$a.md is not told to Read guides/readiness.md outside the fallback (injected)" || fail "$a.md is missing or tells its role to Read guides/readiness.md, which the hook injects"
done
grep -qE 'Read.*guides/team-contract\.md' "$H/commands/planner.md" && ok "commands/planner.md (inline) Reads guides/team-contract.md" || fail "commands/planner.md runs the planner inline without Reading guides/team-contract.md"
awk '/^- \*\*Planning:\*\*/{f=1;print;next} f&&/^(- |## |$)/{exit} f' "$FF" | tr '\n' ' ' | grep -qE 'Read +`?(\.claude/)?guides/team-contract\.md' \
  && ok "feature-flow.md: inline planning Reads guides/team-contract.md" || fail "feature-flow.md: inline planning never Reads guides/team-contract.md"
for c in "$FF" "$H/commands/fix-bug.md"; do   # the lead writes DECISION blocks and delivers answers by § Questions
  sed -n '/^Contract:/,/^$/p' "$c" | tr '\n' ' ' | grep -qE 'Read.*guides/team-contract\.md' && ok "$(basename "$c"): the lead Reads guides/team-contract.md" || fail "$(basename "$c"): the lead never Reads guides/team-contract.md"
done
TCROW=$(grep -F '](./guides/team-contract.md)' "$H/CLAUDE.md" | head -1)
for c in coder tester reviewer planner '`/planner`' '`/feature-flow`'; do
  printf '%s' "$TCROW" | grep -qE "(^|[ ,|(])$c([ ,|)]|$)" && ok "CLAUDE.md guides table: team-contract.md row names $c" || fail "CLAUDE.md guides table: no team-contract.md row naming $c"
done
# the table says a consumer Reads its guide before starting, and CLAUDE.md loads into every peer: the
# ai-workflow.md row names the peers only scoped to the lines their files cite, never as whole-guide readers
AWROW=$(grep -F '](./guides/ai-workflow.md)' "$H/CLAUDE.md" | head -1)
AWSCOPE='coder, tester, reviewer, planner: only the § Team protocol and § Bug mode lines their files cite'
for c in coder tester reviewer planner; do
  { printf '%s' "$AWROW" | grep -qF -- "$AWSCOPE" && [ "$(printf '%s' "$AWROW" | grep -oE "(^|[ ,|(])$c([ ,|):]|$)" | wc -l)" = 1 ]; } \
    && ok "CLAUDE.md guides table: the ai-workflow.md row names $c only scoped to the lines its file cites" || fail "CLAUDE.md guides table: the ai-workflow.md row names $c as a consumer of the whole guide (want '$AWSCOPE')"
done

# CLAUDE.md is an index (Task 7): it loads into the main session and every agent without omitClaudeMd,
# so the maintenance detail (loading classes, packs, the hooks table, maintaining) lives in
# guides/harness-maintenance.md, which the main session Reads when it changes .claude/ or explains a denial
CLAUDE_MD_MAX=7000   # § 5n pins the value: raising it is a deliberate edit of both
CMB=$(wc -c < "$H/CLAUDE.md"); CMB=${CMB// /}
[ "$CMB" -le "$CLAUDE_MD_MAX" ] && ok "CLAUDE.md is $CMB bytes, within its $CLAUDE_MD_MAX-byte ceiling" || fail "CLAUDE.md is $CMB bytes, over its $CLAUDE_MD_MAX-byte ceiling (move detail to guides/harness-maintenance.md)"
# The core rules marked load: always load into every session and most agents. CLASS1_MAX is their sum when
# this landed (42,350 bytes on 2026-12-08), rounded up to the next 100. Raising it is a deliberate act: an
# edit to this number, reviewed like any other, not a side effect of a growing rule.
CLASS1_MAX=42400
C1B=0; for f in "$H"/rules/*.md; do fm "$f" | grep -qx 'load: always' && C1B=$((C1B + $(wc -c < "$f"))); done
[ "$C1B" -le "$CLASS1_MAX" ] && ok "core load: always rules total $C1B bytes, within CLASS1_MAX $CLASS1_MAX" || fail "core load: always rules total $C1B bytes, over CLASS1_MAX $CLASS1_MAX (trim a rule, move detail to a guide, or raise CLASS1_MAX on purpose)"
check "guides/harness-maintenance.md exists" test -f "$HM"
grep -qE '^\| \[harness-maintenance\.md\]\(\./guides/harness-maintenance\.md\) \| main session \| [^|]*\.claude/[^|]*\|$' "$H/CLAUDE.md" \
  && ok "CLAUDE.md guides table: harness-maintenance.md row, consumer main session, read when changing .claude/" || fail "CLAUDE.md guides table: no harness-maintenance.md row with consumer 'main session' and a 'Main session reads it when…' cell naming .claude/"
grep -qxF '| Hook | Event | What it does |' "$HM" 2>/dev/null && ok "harness-maintenance.md has the hooks table" || fail "harness-maintenance.md lacks the hooks table"
grep -qF '| Hook | Event |' "$H/CLAUDE.md" && fail "CLAUDE.md still has the hooks table (it moved to harness-maintenance.md)" || ok "CLAUDE.md has no hooks table"
for hk in git-guard.sh sentry-read-gate.sh lock-gate.sh session-context.sh confluence-draft-gate.sh quote-verify-gate.sh review-bash-gate.sh role-context.sh; do
  grep -qE "^\| \`$hk\` \|" "$HM" 2>/dev/null && ok "harness-maintenance.md hooks table has a $hk row" || fail "harness-maintenance.md hooks table has no $hk row"
done
grep -qxF '## Role context' "$HM" 2>/dev/null && ok "harness-maintenance.md has § Role context (map, chunks, fallback, log, making a role narrow)" || fail "harness-maintenance.md lacks § Role context"
[ ! -f "$ROOT/README.md" ] || [ "$H" != "$ROOT/core" ] || { grep -qF '2.1.271' "$ROOT/README.md" && ok "README.md names Claude Code 2.1.271 for the role-context saving" || fail "README.md does not say the saving needs Claude Code 2.1.271"; }
grep -qxF '| Pack | What it adds (moved out of core) | Requires |' "$HM" 2>/dev/null && ok "harness-maintenance.md has the pack table" || fail "harness-maintenance.md lacks the pack table"
grep -qxF '## Packs' "$H/CLAUDE.md" && fail "CLAUDE.md still has § Packs (the mechanics moved to harness-maintenance.md)" || ok "CLAUDE.md has no § Packs"
# moved sentences, each pinned by a phrase in the guide that now carries it
for ph in '**loading classes**' 'Project-owned rules go in `rules/project/`' 'When adding a convention, prefer extending an existing rule file' \
          '**Selecting.**' '**Where pack files land.**' '**The pack index**' '**Surfaces.**' "runs a pack's checks when the pack is installed" \
          'Registered in [settings.json]' 'They need `node` ≥18 on `PATH`' 'The installer lists such files' 'vendored `vendor/js-yaml.min.cjs`' \
          '**Agent files load at session start.**' 'verify-quote.sh <url>' 'prune-session.py' 'findings-template.md'; do
  tr '\n' ' ' < "$HM" 2>/dev/null | grep -qF -- "$ph" && ok "harness-maintenance.md carries the moved text '$ph'" || fail "harness-maintenance.md lost the moved text '$ph'"
done
# what stays in the index: the direct-dispatch and Prerequisites lines, and the denial line
for ph in 'may be dispatched directly by the main session' '**Prerequisites** (plugins the agents invoke)' 'A denial is **policy, not an error**'; do
  tr '\n' ' ' < "$H/CLAUDE.md" | grep -qF -- "$ph" && ok "CLAUDE.md keeps '$ph'" || fail "CLAUDE.md lost '$ph'"
done

echo "== 5n. Readiness (2026-12-10) =="
# scripts/prover.cjs holds the test prover's worktree actions: open, run, try, close. A mutant must never
# land in the tree the prover was opened on (design Anti-goals, Acceptance 4), so these fixtures check the
# owner's tree after every step: its status, its branches and a checksum of every file outside .git.
PV="$H/scripts/prover.cjs"; TPA="$AG/test-prover.md"
check "scripts/prover.cjs exists" test -f "$PV"
# prover.cjs reads the project.md two folders above itself. Run a copy from an install that has none, or an
# adopter's own keys (prover.siblings puts the worktree deeper) decide these fixtures (acceptance, 2026-12-22)
PVI=$(mktemp -d); mkdir -p "$PVI/.claude/scripts" "$PVI/.claude/hooks/lib"
cp "$PV" "$PVI/.claude/scripts/" 2>/dev/null; cp "$H/hooks/lib/review-paths.cjs" "$PVI/.claude/hooks/lib/" 2>/dev/null
PV="$PVI/.claude/scripts/prover.cjs"
PVX=$(mktemp -d); PVT="$PVX/tree"; mkdir -p "$PVT"; PVT=$(cd "$PVT" && pwd -P); PVLIVE=""
git -C "$PVT" init -q; git -C "$PVT" config user.email hc@local; git -C "$PVT" config user.name harness-check
printf 'function add(a, b) {\n  return a + b;\n}\nfunction mul(a, b) {\n  return a * b;\n}\nmodule.exports = { add, mul };\n' > "$PVT/lib.js"
printf 'const { add } = require("./lib");\nif (add(2, 3) !== 5) { console.error("add is broken"); process.exit(1); }\nconsole.log("ok");\n' > "$PVT/test.js"
printf 'ignored.log\n' > "$PVT/.gitignore"; ln -s ../../.. "$PVT/lnk"   # inside a worktree, lnk resolves to the owner's tree
git -C "$PVT" add -A; git -C "$PVT" commit -qm base
printf 'module.exports.VERSION = 2;\n' >> "$PVT/lib.js"; printf 'untracked\n' > "$PVT/notes.txt"; printf 'noise\n' > "$PVT/ignored.log"
pv() { PVOUT=$(node "$PV" "$@" 2>/dev/null </dev/null); PVRC=$?; }   # pv <args>: PVOUT is its JSON, PVRC its exit code
pvj() { printf '%s' "$PVOUT" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const v=JSON.parse(s)[process.argv[1]];process.stdout.write(v===undefined?"<none>":typeof v==="object"?JSON.stringify(v):String(v))}catch{process.stdout.write("<bad json>")}})' "$1"; }
pvsum() { (cd "$1" && find . \( -path ./.git -o -path ./.claude/worktrees \) -prune -o \( -type f -o -type l \) -print0 | LC_ALL=C sort -z | xargs -0 sha1sum 2>/dev/null; ls -A .claude 2>/dev/null | grep -vx worktrees) | sha1sum; }
pvown() { [ "$(pvsum "$PVT")" = "$PVS0" ] && [ "$(git -C "$PVT" status --porcelain)" = "$PVST0" ] && [ "$(git -C "$PVT" branch --list)" = "$PVBR0" ]; }   # the owner's tree is as it was
PVS0=$(pvsum "$PVT"); PVST0=$(git -C "$PVT" status --porcelain); PVBR0=$(git -C "$PVT" branch --list)
pvex() { if [ -f "$PVT/.git/info/exclude" ]; then sha1sum < "$PVT/.git/info/exclude"; else echo absent; fi; }; PVEX0=$(pvex)
pvtagged() { for p in /proc/[0-9]*; do tr '\0' '\n' 2>/dev/null < "$p/environ" | grep -q "^PROVER_RUN=$1-" && echo "${p#/proc/}"; done; }   # pvtagged <id>: pids carrying that worktree's run tag
pv open --tree "$PVT"; PVW=$(pvj worktree); PVID=$(pvj id); PVIG=$(pvj ignored)
{ [ "$PVRC" = 0 ] && [ -d "$PVW" ] && [ "$(dirname "$PVW")" = "$PVT/.claude/worktrees" ] && [ "$(basename "$PVW")" = "prover-$PVID" ]; } \
  && ok "open: prints {worktree, id}, the worktree is <tree>/.claude/worktrees/prover-<id>" || fail "open: rc $PVRC, '$PVOUT'"
{ grep -qxF 'module.exports.VERSION = 2;' "$PVW/lib.js" 2>/dev/null && [ "$(cat "$PVW/notes.txt" 2>/dev/null)" = untracked ] && [ ! -e "$PVW/ignored.log" ]; } \
  && ok "open: the worktree holds the tracked edit and the untracked file, not the ignored one" || fail "open: tracked edit, untracked file or ignored file wrong in '$PVW'"
pvown && ok "open: the owner's tree is unchanged (files, git status --porcelain, git branch --list)" || fail "open changed the owner's tree: status '$(git -C "$PVT" status --porcelain | paste -sd';')', branches '$(git -C "$PVT" branch --list | paste -sd';')'"
[ "$(git -C "$PVW" rev-parse --abbrev-ref HEAD 2>/dev/null)" = HEAD ] && ok "open: the worktree is detached (no branch created)" || fail "open: the worktree is on a branch"
[ "$PVIG" = true ] && ok "open: ignored: true (the new .claude/worktrees/.gitignore covers the worktree)" || fail "open: ignored is '$PVIG', want true"
PVWS0=$(pvsum "$PVW")
pvpatch() { printf -- "$2" > "$PVX/$1.diff"; }   # pvpatch <name> <printf text>
pvpatch add 'diff --git a/lib.js b/lib.js\n--- a/lib.js\n+++ b/lib.js\n@@ -1,3 +1,3 @@\n function add(a, b) {\n-  return a + b;\n+  return a - b;\n }\n'
pvpatch mul 'diff --git a/lib.js b/lib.js\n--- a/lib.js\n+++ b/lib.js\n@@ -4,3 +4,3 @@\n function mul(a, b) {\n-  return a * b;\n+  return a / b;\n }\n'
pvpatch missing 'diff --git a/nope.js b/nope.js\n--- a/nope.js\n+++ b/nope.js\n@@ -1 +1 @@\n-x\n+y\n'
pvpatch up 'diff --git a/../x b/../x\nnew file mode 100644\n--- /dev/null\n+++ b/../x\n@@ -0,0 +1 @@\n+escaped\n'
pvpatch up-plain '--- /dev/null\n+++ b/../x\n@@ -0,0 +1 @@\n+escaped\n'
pvpatch claude 'diff --git a/.claude/y b/.claude/y\nnew file mode 100644\n--- /dev/null\n+++ b/.claude/y\n@@ -0,0 +1 @@\n+inside\n'
pvpatch lnk 'diff --git a/lnk/escaped.txt b/lnk/escaped.txt\nnew file mode 100644\n--- /dev/null\n+++ b/lnk/escaped.txt\n@@ -0,0 +1 @@\n+escaped\n'
pvtry() { # pvtry <patch> <want result> <description>: try, then the result, a clean worktree and an unchanged owner's tree
  pv try --worktree "$PVW" --patch "$PVX/$1.diff" --cmd 'node test.js' --timeout 30
  { [ "$PVRC" = 0 ] && [ "$(pvj result)" = "$2" ] && [ "$(pvj clean)" = true ] && [ "$(pvsum "$PVW")" = "$PVWS0" ] && pvown; } \
    && ok "try: $3 → $2, the worktree back to its clean state, the owner's tree unchanged" || fail "try: $3: rc $PVRC, result '$(pvj result)' (want $2), clean '$(pvj clean)', worktree clean $([ "$(pvsum "$PVW")" = "$PVWS0" ] && echo yes || echo no), owner unchanged $(pvown && echo yes || echo no): $(printf '%s' "$PVOUT" | head -c 300)"
}
pvtry add killed "a patch breaking the tested function"
[ "$(pvj applied)" = true ] && [ "$(pvj exit)" = 1 ] && ok "try: the killed mutant was applied and its run exited 1" || fail "try: killed mutant: applied '$(pvj applied)', exit '$(pvj exit)'"
pvtry mul survived "a patch breaking the untested function"
pvtry missing not_run "a patch for a missing file"
[ "$(pvj applied)" = false ] && ok "try: a patch that does not apply reports applied: false" || fail "try: missing-file patch reports applied '$(pvj applied)'"
for p in up up-plain claude lnk; do
  pvtry "$p" not_run "a patch touching $(sed -n 's|^+++ b/||p' "$PVX/$p.diff") ($p.diff)"
done
{ [ ! -e "$PVT/.claude/worktrees/x" ] && [ ! -e "$PVX/x" ] && [ ! -e "$PVW/.claude/y" ] && [ ! -e "$PVT/escaped.txt" ]; } \
  && ok "try: nothing written for the ../x, .claude/y and symlinked-parent patches" || fail "try: an escaping patch wrote a file"
# wave 2 (A2, 2026-12-14): a call-site mutant changes a line outside the diff's hunks, often in a file the diff
# did not touch. The script checks a patch's paths, never its place in the diff, and that stays so (the agent
# keeps call-site mutants off test files and .claude/): a patch on an unchanged file applies like any other
pvpatch callsite 'diff --git a/test.js b/test.js\n--- a/test.js\n+++ b/test.js\n@@ -3 +3 @@\n-console.log("ok");\n+console.log("ok", false);\n'
pvtry callsite survived "a patch on a file the diff did not change"
[ "$(pvj applied)" = true ] && ok "try: the call-site patch on an unchanged file was applied" || fail "try: call-site patch: applied '$(pvj applied)', reason '$(pvj reason)'"
# wave 3 (2026-12-15): an assertion try (form a) is one patch on two files, written as the agent writes it: the
# code mutant's diff -u, then the test file's with the assertion that failed deleted. Both halves are in place for
# the one run (the command checks each before it runs the test), and both files are restored after it
PVA="$PVX/assert"; mkdir -p "$PVA"; cp "$PVW/lib.js" "$PVW/test.js" "$PVA/"
sed -i 's/return a + b;/return a - b;/' "$PVA/lib.js"; sed -i '/add(2, 3) !== 5/d' "$PVA/test.js"
{ diff -u --label a/lib.js --label b/lib.js "$PVW/lib.js" "$PVA/lib.js"; diff -u --label a/test.js --label b/test.js "$PVW/test.js" "$PVA/test.js"; } > "$PVX/assert.diff"
pv try --worktree "$PVW" --patch "$PVX/assert.diff" --cmd 'grep -qF "a - b" lib.js && ! grep -qF "add(2, 3)" test.js && node test.js' --timeout 30
{ [ "$PVRC" = 0 ] && [ "$(pvj applied)" = true ] && [ "$(pvj result)" = survived ] && [ "$(pvj clean)" = true ] && [ "$(pvsum "$PVW")" = "$PVWS0" ] \
    && grep -qF 'add(2, 3) !== 5' "$PVW/test.js" && grep -qF 'return a + b;' "$PVW/lib.js" && pvown; } \
  && ok "try: a two-file patch (a code mutant plus its test's failing assertion deleted) applies both halves for the run, then restores both: clean, the owner's tree unchanged" \
  || fail "try: two-file assertion patch: rc $PVRC, applied '$(pvj applied)', result '$(pvj result)' (want survived), clean '$(pvj clean)', worktree clean $([ "$(pvsum "$PVW")" = "$PVWS0" ] && echo yes || echo no): $(printf '%s' "$PVOUT" | head -c 300)"
# wave 2 (A5): run --touch <file> sets that file's mtime to now before the command, so a compiled stack rebuilds
# and the prover's calibration run includes one rebuild; content and clean state stay; a path outside is refused
pvmt() { node -e 'process.stdout.write(String(Math.floor(require("fs").statSync(process.argv[1]).mtimeMs/1000)))' "$1"; }
node -e 'const t=new Date("2001-01-01T00:00:00Z");require("fs").utimesSync(process.argv[1],t,t)' "$PVW/lib.js"; PVM0=$(pvmt "$PVW/lib.js")
pv run --worktree "$PVW" --touch lib.js --cmd 'node test.js' --timeout 30
{ [ "$PVRC" = 0 ] && [ "$(pvj exit)" = 0 ] && [ "$(pvmt "$PVW/lib.js")" -gt "$PVM0" ] && [ "$(pvsum "$PVW")" = "$PVWS0" ] && pvown; } \
  && ok "run --touch lib.js: the file's mtime moves to now, its content and the owner's tree stay" || fail "run --touch: rc $PVRC, exit '$(pvj exit)', mtime $PVM0 → $(pvmt "$PVW/lib.js"): $(printf '%s' "$PVOUT" | head -c 300)"
PVTB=""; for t in ../x .claude/y nope.js lnk/x; do pv run --worktree "$PVW" --touch "$t" --cmd 'touch RAN'; [ "$PVRC" = 2 ] && [ ! -e "$PVW/RAN" ] || PVTB="$PVTB $t"; done
[ -z "$PVTB" ] && ok "run --touch refuses ../x, .claude/y, a missing file and a path through a symlink (exit 2, the command not run)" || fail "run --touch accepted:$PVTB"
pvtry add killed "a patch after run --touch (the clean state holds)"
# a hung test command is killed with its whole process group; the detector is shown to see a process first
pvleft() { if [ -d /proc/self ]; then for p in /proc/[0-9]*; do [ "$(readlink "$p/cwd" 2>/dev/null)" = "$PVW" ] && echo "${p#/proc/}"; done; else pgrep -f "sleep 3[01]" ; fi; }
(cd "$PVW" && exec sleep 5) & PVCTL=$!; sleep 0.3
[ -n "$(pvleft)" ] && ok "positive control: the process detector sees a process running in the worktree" || fail "positive control: the process detector sees nothing"
kill "$PVCTL" 2>/dev/null; wait "$PVCTL" 2>/dev/null
pv try --worktree "$PVW" --patch "$PVX/mul.diff" --cmd 'bash -c "sleep 31" & sleep 30' --timeout 1
{ [ "$(pvj result)" = killed ] && [ "$(pvj timed_out)" = true ] && [ "$(pvj clean)" = true ] && awk -v s="$(pvj seconds)" 'BEGIN{exit !(s+0 < 10)}'; } \
  && ok "try: --cmd 'sleep 30' --timeout 1 → killed, timed_out: true, back within 10 s" || fail "try: timeout: $(printf '%s' "$PVOUT" | head -c 300)"
sleep 0.3; [ -z "$(pvleft)" ] && ok "try: no process of the timed-out command is left (child and grandchild)" || fail "try: processes left after the timeout: $(pvleft | paste -sd' ')"
pvown && [ "$(pvsum "$PVW")" = "$PVWS0" ] && ok "try: after the timeout, the worktree is clean and the owner's tree unchanged" || fail "try: after the timeout, worktree or owner's tree changed"
# a prover stopped mid-run (Acceptance 4): SIGTERM restores and kills its test; after SIGKILL the mutant stays in
# the worktree only, and the next try restores it and kills what the dead run left running
node "$PV" try --worktree "$PVW" --patch "$PVX/mul.diff" --cmd 'sleep 30' --timeout 60 >/dev/null 2>&1 </dev/null & PVK=$!
sleep 1; grep -qF 'a / b' "$PVW/lib.js" && PVMID=1 || PVMID=0; kill -TERM "$PVK" 2>/dev/null; wait "$PVK" 2>/dev/null; sleep 0.3
{ [ "$PVMID" = 1 ] && [ "$(pvsum "$PVW")" = "$PVWS0" ] && [ -z "$(pvleft)" ] && pvown; } \
  && ok "a prover stopped with SIGTERM mid-run restores the worktree, kills its test, and the owner's tree is unchanged" || fail "SIGTERM mid-run: mutant seen $PVMID, worktree clean $([ "$(pvsum "$PVW")" = "$PVWS0" ] && echo yes || echo no), left '$(pvleft | paste -sd' ')'"
node "$PV" try --worktree "$PVW" --patch "$PVX/mul.diff" --cmd 'sleep 30' --timeout 60 >/dev/null 2>&1 </dev/null & PVK=$!
sleep 1; kill -KILL "$PVK" 2>/dev/null; wait "$PVK" 2>/dev/null
{ grep -qF 'a / b' "$PVW/lib.js" && pvown; } && ok "a prover killed with SIGKILL mid-run leaves its mutant in the worktree only, the owner's tree unchanged" || fail "SIGKILL mid-run: the mutant is not in the worktree, or the owner's tree changed"
pvtry add killed "the next try after a SIGKILL"
[ -z "$(pvleft)" ] && ok "the next try kills the test the killed prover left running" || fail "processes left after the next try: $(pvleft | paste -sd' ')"
# the clean state covers untracked and ignored files: a dead run's added files and a test's junk never reach the next mutant
pvpatch newtest 'diff --git a/test-extra.js b/test-extra.js\nnew file mode 100644\n--- /dev/null\n+++ b/test-extra.js\n@@ -0,0 +1 @@\n+process.exit(1);\ndiff --git a/ignored.log b/ignored.log\nnew file mode 100644\n--- /dev/null\n+++ b/ignored.log\n@@ -0,0 +1 @@\n+mutant\n'
PVALL='for f in test*.js; do node "$f" || exit 1; done; [ ! -e ignored.log ]'
node "$PV" try --worktree "$PVW" --patch "$PVX/newtest.diff" --cmd 'sleep 30' --timeout 60 >/dev/null 2>&1 </dev/null & PVK=$!
sleep 1; [ -e "$PVW/test-extra.js" ] && PVMID=1 || PVMID=0; kill -KILL "$PVK" 2>/dev/null; wait "$PVK" 2>/dev/null
pv try --worktree "$PVW" --patch "$PVX/mul.diff" --cmd "$PVALL" --timeout 30
{ [ "$PVMID" = 1 ] && [ "$(pvj result)" = survived ] && [ "$(pvj clean)" = true ] && [ ! -e "$PVW/test-extra.js" ] && [ ! -e "$PVW/ignored.log" ] && [ "$(pvsum "$PVW")" = "$PVWS0" ]; } \
  && ok "after a SIGKILL mid-try, the next try removes the dead run's added files (untracked and ignored): a survivor stays survived" || fail "SIGKILL with added files: mutant seen $PVMID, next result '$(pvj result)' (want survived), clean '$(pvj clean)', test-extra.js $([ -e "$PVW/test-extra.js" ] && echo left || echo gone), ignored.log $([ -e "$PVW/ignored.log" ] && echo left || echo gone)"
pv try --worktree "$PVW" --patch "$PVX/mul.diff" --cmd 'touch junk.txt; node test.js' --timeout 30
{ [ "$(pvj result)" = survived ] && [ "$(pvj clean)" = true ] && [ ! -e "$PVW/junk.txt" ] && [ "$(pvsum "$PVW")" = "$PVWS0" ]; } \
  && ok "a file the test command wrote is removed by the restore" || fail "junk: result '$(pvj result)', clean '$(pvj clean)', junk.txt $([ -e "$PVW/junk.txt" ] && echo left || echo gone)"
# wave 4 (item 3, the sender's reproduction): a run that leaves an untracked file, then a refused patch. The try
# settles first, so the refusal reports the state after the restore (clean: true), never a stale clean: false
pv run --worktree "$PVW" --cmd 'touch runjunk.txt'
pv try --worktree "$PVW" --patch "$PVX/claude.diff" --cmd 'node test.js' --timeout 30
{ [ "$(pvj result)" = not_run ] && [ "$(pvj clean)" = true ] && [ ! -e "$PVW/runjunk.txt" ] && [ "$(pvsum "$PVW")" = "$PVWS0" ] && pvown; } \
  && ok "a refused patch after a run that left an untracked file: not_run, clean: true (settled before the refusal is judged)" || fail "refusal after a dirty run: result '$(pvj result)', clean '$(pvj clean)' (want not_run/true), runjunk.txt $([ -e "$PVW/runjunk.txt" ] && echo left || echo gone)"
# an untracked file made before the first try (by setup or the baseline) is restored by content, not just by name
pv open --tree "$PVT"; PVWG=$(pvj worktree)
pv run --worktree "$PVWG" --cmd 'printf "module.exports = 1;\n" > gen.js'
pvpatch gen 'diff --git a/gen.js b/gen.js\n--- a/gen.js\n+++ b/gen.js\n@@ -1 +1 @@\n-module.exports = 1;\n+module.exports = 2;\n'
pv try --worktree "$PVWG" --patch "$PVX/gen.diff" --cmd 'node test.js' --timeout 30; PVG1=$(pvj result)/$(pvj clean)
grep -qxF 'module.exports = 1;' "$PVWG/gen.js" 2>/dev/null && PVG1="$PVG1/restored" || PVG1="$PVG1/$(cat "$PVWG/gen.js" 2>/dev/null || echo missing)"
pv try --worktree "$PVWG" --patch "$PVX/mul.diff" --cmd 'printf "x\n" >> gen.js; node test.js' --timeout 30; PVG2=$(pvj result)/$(pvj clean)
grep -qxF 'module.exports = 1;' "$PVWG/gen.js" 2>/dev/null && [ "$(wc -l < "$PVWG/gen.js")" = 1 ] && PVG2="$PVG2/restored" || PVG2="$PVG2/changed"
{ [ "$PVG1" = survived/true/restored ] && [ "$PVG2" = survived/true/restored ]; } \
  && ok "an untracked file from before the first try is restored by content after a patch and after a test that appended to it" || fail "untracked baseline content: patched '$PVG1', appended '$PVG2' (want survived/true/restored)"
# wave 4 (item 6): a worktree shares the main repo's git dir, so a setup's install script (a git-hooks manager) can
# rewrite the owner's hooks or config. open fingerprints hooks/ and config; run and try report a change
pv run --worktree "$PVWG" --cmd 'true'; PVGD0=$(pvj git_dir_changed)
pv run --worktree "$PVWG" --cmd "printf 'x\n' > '$PVT/.git/hooks/hc-wave4'"
{ [ "$PVGD0" = false ] && [ "$(pvj git_dir_changed)" = true ] && pvj git_dir_changes | grep -qF 'hooks/hc-wave4 added'; } \
  && ok "run: a command that writes into the main repo's .git/hooks reports git_dir_changed: true with the hook named (false before)" || fail "git dir, hooks: before '$PVGD0', after '$(pvj git_dir_changed)', changes '$(pvj git_dir_changes)'"
# fix round 1: each call reports what changed during that call (Minor 1), by content (I2): a later quiet call says
# false; a rewrite with identical bytes (a git-hooks manager reinstalling, `git config` setting a value it has) is
# not a change; a removal is
pv run --worktree "$PVWG" --cmd 'true'; PVGD1=$(pvj git_dir_changed)/$(pvj git_dir_changes)
[ "$PVGD1" = "false/<none>" ] && ok "run: the call after a hook was added reports git_dir_changed: false (each call against the one before, fix round 1)" || fail "git dir, the next quiet call: '$PVGD1' (want false/<none>: compared with the previous call)"
pv run --worktree "$PVWG" --cmd "printf 'x\n' > '$PVT/.git/hooks/hc-wave4'; cp '$PVT/.git/config' cfg.tmp && sleep 0.05 && cat cfg.tmp > '$PVT/.git/config'; rm -f cfg.tmp"
PVGD2=$(pvj git_dir_changed)/$(pvj git_dir_changes)
[ "$PVGD2" = "false/<none>" ] && ok "run: a hook and the config rewritten with identical bytes report git_dir_changed: false (by content, fix round 1)" || fail "git dir, identical rewrite: '$PVGD2' (want false/<none>)"
pv run --worktree "$PVWG" --cmd "rm -f '$PVT/.git/hooks/hc-wave4'"
{ [ "$(pvj git_dir_changed)" = true ] && pvj git_dir_changes | grep -qF 'hooks/hc-wave4 removed'; } \
  && ok "run: a command that removes a hook reports it removed" || fail "git dir, hook removed: '$(pvj git_dir_changed)' '$(pvj git_dir_changes)'"
pv try --worktree "$PVWG" --patch "$PVX/mul.diff" --cmd "git config --file '$PVT/.git/config' hc.wave4 1; node test.js" --timeout 30
{ [ "$(pvj result)" = survived ] && [ "$(pvj git_dir_changed)" = true ] && pvj git_dir_changes | grep -qF 'config changed'; } \
  && ok "try: a test command that writes the main repo's git config reports git_dir_changed: true, config changed" || fail "git dir, config: result '$(pvj result)', '$(pvj git_dir_changed)', '$(pvj git_dir_changes)'"
git -C "$PVT" config --unset hc.wave4 2>/dev/null
pv run --worktree "$PVWG" --cmd "git config --file '$PVT/.git/config' user.name \"\$(git config --file '$PVT/.git/config' user.name)\""
[ "$(pvj git_dir_changed)/$(pvj git_dir_changes)" = "true/[\"config changed\"]" ] && PVGD3=reported || PVGD3=quiet
pv run --worktree "$PVWG" --cmd "git config --file '$PVT/.git/config' user.name \"\$(git config --file '$PVT/.git/config' user.name)\""
[ "$(pvj git_dir_changed)" = false ] && ok "run: git config setting a value it already has is no change (the review's reproduction; the call before reported the unset made between calls: $PVGD3)" || fail "git dir, git config with the same value: '$(pvj git_dir_changed)' '$(pvj git_dir_changes)'"
pv close --worktree "$PVWG"
# the sweep after a run kills only processes tagged with this worktree's run (PROVER_RUN), also one that left the group
if [ -d /proc/self ] && command -v setsid >/dev/null 2>&1; then
  (cd "$PVW" && exec sleep 20) & PVU=$!; sleep 0.2
  pv try --worktree "$PVW" --patch "$PVX/mul.diff" --cmd 'setsid sleep 33 & sleep 30' --timeout 1; sleep 0.3
  { [ "$(pvj result)" = killed ] && kill -0 "$PVU" 2>/dev/null && [ "$(pvleft | paste -sd' ')" = "$PVU" ] && [ -z "$(pvtagged "$PVID")" ]; } \
    && ok "the sweep after a timeout kills the tagged child that left the group (setsid), not an unrelated process in the worktree" || fail "sweep: result '$(pvj result)', unrelated $(kill -0 "$PVU" 2>/dev/null && echo alive || echo killed), left in the worktree '$(pvleft | paste -sd' ')', tagged '$(pvtagged "$PVID" | paste -sd' ')'"
  kill "$PVU" 2>/dev/null; wait "$PVU" 2>/dev/null
  (cd "$PVW" && node "$PV" run --worktree "$PVW" --cmd true 2>"$PVX/pipe.err" </dev/null | cat > "$PVX/pipe.out"); PVPS=$?
  { [ "$PVPS" = 0 ] && grep -qF '"exit":0' "$PVX/pipe.out" && [ ! -s "$PVX/pipe.err" ]; } \
    && ok "run from inside the worktree, piped: the reader survives, the JSON arrives, no stack trace" || fail "piped run from inside the worktree: status $PVPS, out '$(head -c 100 "$PVX/pipe.out")', err '$(head -c 150 "$PVX/pipe.err")'"
else echo "  SKIP  env-tagged sweep fixtures (need /proc and setsid)"; fi
pv run --worktree "$PVW" --cmd 'node test.js'
{ [ "$PVRC" = 0 ] && [ "$(pvj exit)" = 0 ] && [ "$(pvj timed_out)" = false ] && [ "$(pvj tail)" = ok ] && [ "$(pvj seconds)" != "<none>" ]; } \
  && ok "run: {exit: 0, seconds, timed_out: false, tail} for the baseline" || fail "run: '$PVOUT'"
pv run --worktree "$PVW" --cmd 'seq 1 100' --timeout 5
[ "$(pvj tail | wc -l)" = 39 ] && [ "$(pvj tail | tail -1)" = 100 ] && ok "run: tail is the last 40 lines" || fail "run: tail is not the last 40 lines: $(pvj tail | head -c 100)"
# every subcommand that takes --worktree refuses the owner's tree, a symlink to it, and a prover-* folder git does not know
ln -s "$PVT" "$PVT/.claude/worktrees/prover-evil"; mkdir -p "$PVT/.claude/worktrees/prover-fake"
for w in "$PVT" "$PVT/.claude/worktrees/prover-evil" "$PVT/.claude/worktrees/prover-fake"; do
  pv run --worktree "$w" --cmd 'touch PWNED'; r1=$PVRC$(pvj error | grep -c '^refused: ')
  pv try --worktree "$w" --patch "$PVX/add.diff" --cmd 'touch PWNED' --timeout 5; r2=$PVRC$(pvj error | grep -c '^refused: ')
  pv close --worktree "$w"; r3=$PVRC$(pvj error | grep -c '^refused: ')
  { [ "$r1$r2$r3" = 212121 ] && [ ! -e "$PVT/PWNED" ] && [ ! -e "$w/PWNED" ] && grep -qF 'return a + b' "$PVT/lib.js" && [ -e "$PVT/.claude/worktrees/prover-fake" ]; } \
    && ok "run, try and close refuse --worktree ${w#$PVX/} (exit 2, 'refused: …') and write nothing" || fail "a subcommand accepted --worktree ${w#$PVX/} (exit and refused-count: run $r1, try $r2, close $r3; want 21 each)"
done
rm -f "$PVT/.claude/worktrees/prover-evil"; rmdir "$PVT/.claude/worktrees/prover-fake"
pvown && ok "the owner's tree is unchanged after the refusals" || fail "the owner's tree changed during the refusals"
# a dead run's worktree is removed by the next open, a live one is kept (Review Focus 3). The owner is the
# process that ran open through a shell, as an agent's Bash tool does: a stand-in session here.
PVSESS='const {execFileSync}=require("child_process"),fs=require("fs");const o=execFileSync("bash",["-c","node \""+process.argv[1]+"\" open --tree \""+process.argv[2]+"\""],{encoding:"utf8"});fs.writeFileSync(process.argv[3],o);setTimeout(()=>{},Number(process.argv[4])*1000)'
node -e "$PVSESS" "$PV" "$PVT" "$PVX/live.json" 120 2>/dev/null & PVLIVE=$!
for _ in $(seq 1 100); do [ -s "$PVX/live.json" ] && break; sleep 0.1; done
node -e "$PVSESS" "$PV" "$PVT" "$PVX/dead.json" 0 2>/dev/null
PVOUT=$(cat "$PVX/dead.json" 2>/dev/null); PVDEAD=$(pvj worktree); PVOUT=$(cat "$PVX/live.json" 2>/dev/null); PVLW=$(pvj worktree)
{ [ "${PVDEAD#$PVT/.claude/worktrees/prover-}" != "$PVDEAD" ] && [ -d "$PVDEAD" ] && [ "${PVLW#$PVT/.claude/worktrees/prover-}" != "$PVLW" ] && [ -d "$PVLW" ]; } \
  && ok "two stand-in sessions opened a worktree each" || fail "stand-in sessions: dead '$PVDEAD', live '$PVLW'"
pv open --tree "$PVT"; PVW3=$(pvj worktree)
{ [ "${PVDEAD#$PVT/}" != "$PVDEAD" ] && [ ! -e "$PVDEAD" ] && ! git -C "$PVT" worktree list | grep -qF "$PVDEAD"; } \
  && ok "open removes a prover worktree whose owner process is dead" || fail "open kept the dead session's worktree '$PVDEAD'"
{ [ -d "$PVLW" ] && git -C "$PVT" worktree list | grep -qF "$PVLW" && [ -d "$PVW" ] && [ -d "$PVW3" ]; } \
  && ok "open keeps a prover worktree whose owner process is alive" || fail "open removed a live worktree ('$PVLW' or '$PVW')"
kill "$PVLIVE" 2>/dev/null; wait "$PVLIVE" 2>/dev/null; PVLIVE=""
node "$PV" try --worktree "$PVW3" --patch "$PVX/mul.diff" --cmd 'sleep 40' --timeout 60 >/dev/null 2>&1 </dev/null & PVK=$!
sleep 1; kill -KILL "$PVK" 2>/dev/null; wait "$PVK" 2>/dev/null; PVID3=$(basename "$PVW3"); PVID3=${PVID3#prover-}; PVORPH=$(pvtagged "$PVID3")
# open removes only what a prover made: never a hand-made prover-* worktree or folder, never a locked one
PVWT="$PVT/.claude/worktrees"
git -C "$PVT" worktree add -q --detach "$PVWT/prover-spike" 2>/dev/null; printf 'wip\n' > "$PVWT/prover-spike/wip.txt"; git -C "$PVT" worktree lock "$PVWT/prover-spike" 2>/dev/null
git -C "$PVT" worktree add -q --detach "$PVWT/prover-0badc0de" 2>/dev/null
mkdir -p "$PVWT/prover-notes"; printf 'mine\n' > "$PVWT/prover-notes/n.txt"
touch -d '20 minutes ago' "$PVWT/prover-spike" "$PVWT/prover-0badc0de" "$PVWT/prover-notes"
# a crash between the marker and the record: a registered worktree, a marker naming a dead owner, no record
sleep 0 & PVDP=$!; wait "$PVDP"
git -C "$PVT" worktree add -q --detach "$PVWT/prover-deadbeef" 2>/dev/null
printf '{"id":"deadbeef","owner":{"pid":%s,"start":"","comm":"node"},"created":%s,"gitdir":"%s"}\n' "$PVDP" "$(($(date +%s) * 1000))" "$(git -C "$PVWT/prover-deadbeef" rev-parse --absolute-git-dir 2>/dev/null)" > "$PVWT/.prover-deadbeef.json"
# a plain prover-<8 hex> folder; hand-made worktrees and a folder beside a stale marker that names nothing created ("gitdir": null) or another worktree
mkdir -p "$PVWT/prover-abcdef12"; printf 'mine\n' > "$PVWT/prover-abcdef12/n.txt"
for h in c0ffee00 c0ffee01; do git -C "$PVT" worktree add -q --detach "$PVWT/prover-$h" 2>/dev/null; printf 'wip\n' > "$PVWT/prover-$h/wip.txt"; done
mkdir -p "$PVWT/prover-0ddba11a"; printf 'mine\n' > "$PVWT/prover-0ddba11a/n.txt"
pvmark() { printf '{"id":"%s","owner":{"pid":%s,"start":"","comm":"node"},"created":%s,"gitdir":%s}\n' "$1" "$PVDP" "$(($(date +%s) * 1000))" "$2" > "$PVWT/.prover-$1.json"; }
pvmark c0ffee00 null; pvmark c0ffee01 '"/nonexistent/.git/worktrees/prover-c0ffee01"'; pvmark 0ddba11a '"/nonexistent/.git/worktrees/prover-0ddba11a"'
touch -d '20 minutes ago' "$PVWT/prover-abcdef12" "$PVWT/prover-c0ffee00" "$PVWT/prover-c0ffee01" "$PVWT/prover-0ddba11a"
PVREC="$(git -C "$PVW3" rev-parse --absolute-git-dir 2>/dev/null)/prover.json"
node -e 'const fs=require("fs"),f=process.argv[1],j=JSON.parse(fs.readFileSync(f,"utf8"));j.heartbeat=0;fs.writeFileSync(f,JSON.stringify(j))' "$PVREC" 2>/dev/null
pv open --tree "$PVT"; PVW4=$(pvj worktree)
{ [ "${PVLW#$PVT/}" != "$PVLW" ] && [ ! -e "$PVLW" ] && ! git -C "$PVT" worktree list | grep -qF "$PVLW"; } && ok "open removes the worktree once its owner has exited" || fail "open kept '$PVLW' after its owner exited"
{ [ "${PVW3#$PVT/}" != "$PVW3" ] && [ ! -e "$PVW3" ] && [ -d "$PVW4" ]; } && ok "open removes a worktree whose heartbeat is older than the lease, though its owner lives" || fail "open kept '$PVW3' with an expired heartbeat"
if [ -d /proc/self ]; then { [ -n "$PVORPH" ] && [ -z "$(pvtagged "$PVID3")" ]; } && ok "open kills the test a killed prover left running before it removes that stale worktree" || fail "orphan of a stale worktree: tagged before '$PVORPH', after '$(pvtagged "$PVID3" | paste -sd' ')'"; fi
{ [ -f "$PVWT/prover-spike/wip.txt" ] && git -C "$PVT" worktree list | grep -qF "$PVWT/prover-spike" && [ -d "$PVWT/prover-0badc0de" ] && git -C "$PVT" worktree list | grep -qF "$PVWT/prover-0badc0de" && [ -f "$PVWT/prover-notes/n.txt" ]; } \
  && ok "open keeps a hand-made, locked prover-* worktree with uncommitted work, an unrecorded prover-<hex> worktree and a plain prover-notes/ folder" || fail "open removed a prover-* it did not make: spike $([ -f "$PVWT/prover-spike/wip.txt" ] && echo kept || echo GONE), 0badc0de $([ -d "$PVWT/prover-0badc0de" ] && echo kept || echo GONE), notes $([ -f "$PVWT/prover-notes/n.txt" ] && echo kept || echo GONE)"
{ [ ! -e "$PVWT/prover-deadbeef" ] && [ ! -e "$PVWT/.prover-deadbeef.json" ] && ! git -C "$PVT" worktree list | grep -qF prover-deadbeef; } \
  && ok "open cleans a crash between the marker and the record (the marker's owner is dead)" || fail "open kept the crashed prover-deadbeef ($([ -e "$PVWT/prover-deadbeef" ] && echo folder) $([ -e "$PVWT/.prover-deadbeef.json" ] && echo marker))"
{ [ -f "$PVWT/prover-abcdef12/n.txt" ] && [ -f "$PVWT/prover-c0ffee00/wip.txt" ] && [ -f "$PVWT/prover-c0ffee01/wip.txt" ] && [ -f "$PVWT/prover-0ddba11a/n.txt" ] \
    && git -C "$PVT" worktree list | grep -qF "$PVWT/prover-c0ffee00 " && git -C "$PVT" worktree list | grep -qF "$PVWT/prover-c0ffee01 "; } \
  && ok "open keeps a plain prover-<8 hex> folder, and hand-made worktrees and a folder beside a stale marker that does not name them" || fail "open removed a prover-<hex> it did not make: abcdef12 $([ -d "$PVWT/prover-abcdef12" ] && echo kept || echo GONE), c0ffee00 $([ -d "$PVWT/prover-c0ffee00" ] && echo kept || echo GONE), c0ffee01 $([ -d "$PVWT/prover-c0ffee01" ] && echo kept || echo GONE), 0ddba11a $([ -d "$PVWT/prover-0ddba11a" ] && echo kept || echo GONE)"
for h in c0ffee00 c0ffee01; do git -C "$PVT" worktree remove --force "$PVWT/prover-$h" 2>/dev/null; done
rm -rf "$PVWT/prover-abcdef12" "$PVWT/prover-0ddba11a"; rm -f "$PVWT"/.prover-*.json
git -C "$PVT" worktree unlock "$PVWT/prover-spike" 2>/dev/null; git -C "$PVT" worktree remove --force "$PVWT/prover-spike" 2>/dev/null
git -C "$PVT" worktree add -q --detach "$PVWT/prover-handmade" 2>/dev/null; printf 'wip\n' > "$PVWT/prover-handmade/wip.txt"; pv close --worktree "$PVWT/prover-handmade"
{ [ "$(pvj removed)" = false ] && [ -f "$PVWT/prover-handmade/wip.txt" ]; } && ok "close leaves an unlocked prover-* worktree that open did not make (no record)" || fail "close removed a hand-made worktree: '$PVOUT'"
git -C "$PVT" worktree remove --force "$PVWT/prover-handmade" 2>/dev/null
pv open --tree "$PVT"; PVWL=$(pvj worktree); printf 'keep\n' > "$PVWL/keep.txt" 2>/dev/null; git -C "$PVT" worktree lock "$PVWL" 2>/dev/null
pv close --worktree "$PVWL"
{ [ "$(pvj removed)" = false ] && [ -f "$PVWL/keep.txt" ] && git -C "$PVT" worktree list --porcelain | grep -qxF "worktree $PVWL"; } \
  && ok "close leaves a locked prover worktree: removed: false, its files and its registration intact" || fail "close on a locked worktree: '$PVOUT', keep.txt $([ -f "$PVWL/keep.txt" ] && echo kept || echo GONE)"
git -C "$PVT" worktree unlock "$PVWL" 2>/dev/null; pv close --worktree "$PVWL"
git -C "$PVT" worktree remove --force "$PVWT/prover-0badc0de" 2>/dev/null; rm -rf "$PVWT/prover-notes"
# a worktree whose restore fails: that try is not_run with clean: false, and every later try refuses until close
if [ "$(id -u)" != 0 ]; then
  pv open --tree "$PVT"; PVWD=$(pvj worktree)
  pv try --worktree "$PVWD" --patch "$PVX/mul.diff" --cmd 'mkdir -p stuck && touch stuck/f && chmod 500 stuck; node test.js' --timeout 30; PVD1=$(pvj result)/$(pvj clean)
  pv try --worktree "$PVWD" --patch "$PVX/add.diff" --cmd 'node test.js' --timeout 30; PVD2=$(pvj result)/$(pvj applied)
  { [ "$PVD1" = not_run/false ] && [ "$PVD2" = not_run/false ] && ! grep -qF 'a - b' "$PVWD/lib.js"; } \
    && ok "a try whose restore fails is not_run with clean: false, and the next try refuses (applies nothing)" || fail "unrestorable worktree: first try '$PVD1' (want not_run/false), next '$PVD2' (want not_run/false)"
  chmod 700 "$PVWD/stuck" 2>/dev/null; pv close --worktree "$PVWD"
fi
# final review (M7): a stale worktree that git worktree remove refused (a lock taken that instant) keeps its
# folder, as close keeps one: a stand-in git takes the lock right before the remove
PVFG="$PVX/fakegit"; mkdir -p "$PVFG"; PVRG=$(command -v git)
printf '#!/bin/sh\nif [ "$3" = worktree ] && [ "$4" = remove ]; then for a; do w=$a; done; "%s" worktree lock "$w" 2>/dev/null; fi\nexec "%s" "$@"\n' "$PVRG" "$PVRG" > "$PVFG/git"; chmod +x "$PVFG/git"
node -e "$PVSESS" "$PV" "$PVT" "$PVX/dead-m7.json" 0 2>/dev/null; PVOUT=$(cat "$PVX/dead-m7.json" 2>/dev/null); PVDM=$(pvj worktree)
PVOUT=$(PATH="$PVFG:$PATH" node "$PV" open --tree "$PVT" 2>/dev/null </dev/null); PVWM=$(pvj worktree)
PVDMR=$(git -C "$PVT" worktree list --porcelain | awk -v w="worktree $PVDM" '$0==w{f=1;next} /^worktree /{f=0} f&&/^locked/{print "locked"}')
{ [ "${PVDM#$PVT/.claude/worktrees/prover-}" != "$PVDM" ] && [ "$PVDMR" = locked ] && [ -d "$PVDM" ]; } \
  && ok "open keeps a stale worktree's folder when git worktree remove refused it (locked that instant), as close does" || fail "open with a refused remove: worktree '$PVDM' registration '${PVDMR:-gone}', folder $([ -d "$PVDM" ] && echo kept || echo DELETED)"
git -C "$PVT" worktree unlock "$PVDM" 2>/dev/null; git -C "$PVT" worktree remove --force "$PVDM" 2>/dev/null; git -C "$PVT" worktree prune 2>/dev/null
[ -n "$PVWM" ] && [ "$PVWM" != "<none>" ] && pv close --worktree "$PVWM"
for w in "$PVW" "$PVW4"; do pv close --worktree "$w"; done
{ [ "$(pvj removed)" = true ] && [ ! -e "$PVW" ] && [ ! -e "$PVW4" ] && ! git -C "$PVT" worktree list | grep -qF '/prover-'; } \
  && ok "close: {removed: true}, the folder is gone and git worktree list no longer names it" || fail "close: '$PVOUT'; left: $(git -C "$PVT" worktree list | grep -F '/prover-' | paste -sd';')"
pvown && ok "the owner's tree is unchanged after the whole run" || fail "the owner's tree changed during the run"
pvtree() { mkdir -p "$1" && git -C "$1" init -q && git -C "$1" -c user.email=hc@local -c user.name=hc commit -q --allow-empty -m base; }
PVT2="$PVX/tree2"; pvtree "$PVT2"; git -C "$PVT2" config core.excludesFile /dev/null   # a global ignore of .claude/ would cover the worktree (§ 2g)
mkdir -p "$PVT2/.claude/worktrees"; printf '# mine\n' > "$PVT2/.claude/worktrees/.gitignore"
pv open --tree "$PVT2"; PVW2=$(pvj worktree); PVIG2=$(pvj ignored)
{ [ "$PVIG2" = false ] && [ "$(cat "$PVT2/.claude/worktrees/.gitignore")" = '# mine' ]; } \
  && ok "open reports ignored: false when an existing .claude/worktrees/.gitignore does not cover the worktree, and leaves that file alone" || fail "existing .gitignore: ignored '$PVIG2' (want false), file now '$(cat "$PVT2/.claude/worktrees/.gitignore" | paste -sd' ')'"
[ -n "$PVW2" ] && [ "$PVW2" != "<none>" ] && pv close --worktree "$PVW2"
PVT3="$PVX/tree3"; pvtree "$PVT3"; mkdir -p "$PVT3/.claude" "$PVX/elsewhere"; ln -s "$PVX/elsewhere" "$PVT3/.claude/worktrees"
pv open --tree "$PVT3"
{ [ "$PVRC" = 2 ] && pvj error | grep -q '^refused: ' && [ -z "$(ls -A "$PVX/elsewhere")" ]; } \
  && ok "open refuses a symlinked .claude/worktrees and writes nothing through it" || fail "symlinked .claude/worktrees: rc $PVRC, '$(printf '%s' "$PVOUT" | head -c 150)', written there: '$(ls -A "$PVX/elsewhere" | paste -sd' ')'"
[ -d "$PVX/elsewhere" ] && for w in "$PVX"/elsewhere/prover-*; do [ -d "$w" ] && git -C "$PVT3" worktree remove --force "$w" 2>/dev/null; done
{ [ "$(pvex)" = "$PVEX0" ] && [ "$(cat "$PVT/.claude/worktrees/.gitignore" 2>/dev/null)" = '*' ]; } \
  && ok "the repo's .git/info/exclude is byte-identical; .claude/worktrees/.gitignore holds '*'" || fail "info/exclude $([ "$(pvex)" = "$PVEX0" ] && echo unchanged || echo CHANGED), .claude/worktrees/.gitignore '$(cat "$PVT/.claude/worktrees/.gitignore" 2>/dev/null)'"
[ -n "$PVLIVE" ] && kill "$PVLIVE" 2>/dev/null
git -C "$PVT" worktree prune 2>/dev/null; rm -rf "$PVX" "$PVI"; PV="$H/scripts/prover.cjs"
# the agent: four tools, loads everything, names the script for every worktree action
if [ -f "$TPA" ]; then ok "agents/test-prover.md exists"; else fail "agents/test-prover.md is missing"; fi
[ "$(tools_of "$TPA" 2>/dev/null)" = "Read, Grep, Glob, Bash" ] && ok "test-prover tools are exactly Read, Grep, Glob, Bash" || fail "test-prover tools are '$(tools_of "$TPA" 2>/dev/null)', want 'Read, Grep, Glob, Bash'"
{ [ -f "$TPA" ] && ! fm "$TPA" | grep -q '^omitClaudeMd:'; } && ok "test-prover has no omitClaudeMd" || fail "test-prover is missing or has omitClaudeMd"
[ "$(model_of "$TPA" 2>/dev/null)" = claude-opus-5-5 ] && ok "test-prover model claude-opus-5-5" || fail "test-prover model is '$(model_of "$TPA" 2>/dev/null)'"
TPT=$(tr '\n' ' ' 2>/dev/null < "$TPA")
for tok in 'ignored: false' 'prover.cjs open' 'prover.cjs run' 'prover.cjs try' 'prover.cjs close' 'revert first' 'per_hunk' 'max_mutants' 'no Tests command' 'no prover recipe' 'measurement lock' 'baseline tests fail' \
           'not a deletion to ask about' 'never-fails' 'killed | survived | not_run' 'revert | conditional | negate | constant | remove-call | call-site' 'RAN | SKIPPED | BLOCKED' 'worktree_removed' '3 × the calibration'; do
  printf '%s' "$TPT" | grep -qF -- "$tok" && ok "test-prover.md names '$tok'" || fail "test-prover.md never names '$tok'"
done
printf '%s' "$TPT" | grep -qE 'git worktree (add|remove)|rm -rf' && fail "test-prover.md has a worktree action that is not prover.cjs (git worktree add/remove, rm -rf)" || ok "test-prover.md touches worktrees only through prover.cjs"
printf '%s' "$TPT" | grep -qF 'guides/readiness.md' && ok "test-prover.md names guides/readiness.md (injected for it)" || fail "test-prover.md never names guides/readiness.md (the map injects it)"
TPROW=$(sed -n '/^## Knob table$/,/^## /p' "$TH" 2>/dev/null | grep -E '^\| `test-prover`')
{ [ -n "$TPROW" ] && [ "$(printf '%s\n' "$TPROW" | trim_cell 3)$(printf '%s\n' "$TPROW" | trim_cell 4)$(printf '%s\n' "$TPROW" | trim_cell 5)" = 111 ] && [ "$(printf '%s\n' "$TPROW" | trim_cell 6)" != "—" ]; } \
  && ok "knob table: test-prover is a singleton with a reason" || fail "knob table: no singleton row with a reason for test-prover: '$TPROW'"
if [ "$H" = "$ROOT/core" ]; then   # the template exists in the harness source repo only
  PTJ=$(sed -n '/^```json harness$/,/^```$/p' "$ROOT/project-template/project.md" | sed '1d;$d')
  printf '%s' "$PTJ" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);process.exit("prover" in j&&j.prover===null&&"readiness" in j&&j.readiness===null?0:1)})' 2>/dev/null \
    && ok "project template: harness keys prover and readiness, both null" || fail "project template: the json harness block lacks \"prover\": null or \"readiness\": null"
  PTT=$(tr '\n' ' ' < "$ROOT/project-template/project.md")
  for tok in '`ignored: false`' '.claude/worktrees/.gitignore' '{"setup", "test_one"}' '"max_iter": 2, "max_mutants": 20, "per_hunk": 3' 'workspace' "load the worktree's source"; do
    printf '%s' "$PTT" | grep -qF -- "$tok" && ok "project template names '$tok' beside the keys" || fail "project template never names '$tok'"
  done
fi
# scripts/tree-delta.sh (Task 3): the files whose patch differs from the reviewed round's snapshot, by kind.
# The snapshot is taken by review-tree.sh, as the gate and the readiness agent take it, so a change to that
# layout breaks this fixture instead of the readiness agent's delta check. Both scripts run from a copy
# with no project.md beside it: an installed project's own generated_paths and test_paths are not the fixture's.
check "scripts/tree-delta.sh exists" test -f "$H/scripts/tree-delta.sh"
check "scripts/review-tree.sh exists+executable" test -x "$H/scripts/review-tree.sh"
TDI=$(mktemp -d); mkdir -p "$TDI/scripts" "$TDI/hooks/lib"; TD="$TDI/scripts/tree-delta.sh"
cp "$H/scripts/tree-delta.sh" "$H/scripts/review-tree.sh" "$TDI/scripts/"; cp "$H/hooks/lib/review-paths.cjs" "$TDI/hooks/lib/"
tdsnap() { bash "$TDI/scripts/review-tree.sh" --tree "$1" snapshot "$2" "$3" >/dev/null 2>&1; }   # tdsnap <tree> <base> <dir>
TDX=$(mktemp -d); TDR="$TDX/repo"; mkdir -p "$TDR"; TDR=$(cd "$TDR" && pwd -P)
git -C "$TDR" init -q; git -C "$TDR" config user.email hc@local; git -C "$TDR" config user.name harness-check
mkdir -p "$TDR/src" "$TDR/tests" "$TDR/X.Tests" "$TDR/docs" "$TDR/doc" "$TDR/assets" "$TDR/notes dir" "$TDR/.claude"
TDF="src/a.ts src/a.test.ts tests/b.py X.Tests/C.cs docs/d.md README.md src/keep.ts src/gone.ts .claude/h.md
     requirements.txt CMakeLists.txt docs/api.ts doc/conf.py src/ABTest.ts src/FooTest.java src/del.ts src/old.ts
     openapi-spec.yaml src/ab-test.ts src/ABTests/x.ts src/specs/schema.ts src/a.spec.ts tests/helpers.ts spec/a_spec.rb
     src/__tests__/a.js test_x.py foo_test.go"
for f in $TDF; do mkdir -p "$TDR/$(dirname "$f")"; printf 'one\n' > "$TDR/$f"; done
for f in "src/my file.ts" "src/also spaced.ts" src/keep2.ts; do printf 'one\n' > "$TDR/$f"; done
for f in a b; do printf 'B\000\001\002one' > "$TDR/assets/$f.bin"; done
git -C "$TDR" add -A; git -C "$TDR" commit -qm base; TDB=$(git -C "$TDR" rev-parse HEAD)
for f in $TDF "src/my file.ts" "src/also spaced.ts"; do printf 'two\n' >> "$TDR/$f"; done; printf 'new\n' > "$TDR/src/new.ts"
for f in a b; do printf 'B\000\001\002two' > "$TDR/assets/$f.bin"; done; printf 'n\n' > "$TDR/notes dir/n x.ts"
tdsnap "$TDR" "$TDB" "$TDX/r1"
{ [ -f "$TDX/r1/files/src/a.ts.patch" ] && grep -qF 'src/new.ts' "$TDX/r1/untracked.sha256" 2>/dev/null; } \
  && ok "tree-delta fixture: review-tree.sh snapshot took r1 (files/<path>.patch, untracked.sha256)" || fail "tree-delta fixture: review-tree.sh snapshot did not run, or its layout changed"
# since the snapshot: an edit, an untouched file, a new file, a file committed unchanged, a revert, a .claude/ edit
printf 'three\n' >> "$TDR/src/a.ts"; printf 'three\n' >> "$TDR/tests/b.py"; printf 'three\n' >> "$TDR/docs/d.md"; printf 'three\n' >> "$TDR/.claude/h.md"
printf 'x\n' > "$TDR/src/new2.ts"; git -C "$TDR" add src/new.ts; git -C "$TDR" commit -qm 'new.ts as it was reviewed'; git -C "$TDR" restore src/gone.ts
# and: a path with spaces, a binary file, a deletion, a rename of a changed file and of an unchanged one
printf 'three\n' >> "$TDR/src/my file.ts"; printf 'B\000\001\002three' > "$TDR/assets/a.bin"; rm "$TDR/src/del.ts"
git -C "$TDR" mv src/old.ts src/moved.ts; git -C "$TDR" mv src/keep2.ts src/moved2.ts
git -C "$TDR" status --porcelain >/dev/null 2>&1
tdsum() { { git -C "$TDR" status --porcelain; sha256sum "$TDR/.git/index"; (cd "$TDX" && find r1 -type f -print0 | sort -z | xargs -0 sha256sum); find "$TDR" -path "$TDR/.git" -prune -o -print | sort; } 2>/dev/null; }
TDS0=$(tdsum)
TDO=$(cd "$TDR" && bash "$TD" "$TDB" "$TDX/r1" 2>/dev/null); TDRC=$?
tdl() { printf '%s\n' "$TDO" | grep -qxF "$(printf '%s\t%s' "$1" "$2")"; }
tdn() { printf '%s\n' "$TDO" | grep -qE "$(printf '\t')$1\$"; }
[ "$TDRC" = 0 ] && ok "tree-delta.sh exits 0" || fail "tree-delta.sh exited $TDRC"
{ tdl code src/a.ts && tdl test tests/b.py && tdl doc docs/d.md; } && ok "tree-delta: files edited since the snapshot are listed with their kind (code, test, doc)" || fail "tree-delta: an edited file is missing or has the wrong kind: '$(printf '%s' "$TDO" | paste -sd';')'"
{ ! tdn src/keep.ts && ! tdn src/a.test.ts && ! tdn X.Tests/C.cs && ! tdn README.md; } && ok "tree-delta: files untouched since the snapshot are not listed" || fail "tree-delta: an untouched file is listed: '$(printf '%s' "$TDO" | paste -sd';')'"
tdl code src/new2.ts && ok "tree-delta: a new file since the snapshot is listed" || fail "tree-delta: the new file src/new2.ts is missing: '$(printf '%s' "$TDO" | paste -sd';')'"
! tdn src/new.ts && ok "tree-delta: a file reviewed untracked and committed unchanged is not listed" || fail "tree-delta: src/new.ts (committed as reviewed) is listed"
tdl code src/gone.ts && ok "tree-delta: a file reverted since the snapshot is listed" || fail "tree-delta: the reverted src/gone.ts is missing: '$(printf '%s' "$TDO" | paste -sd';')'"
! printf '%s\n' "$TDO" | grep -qF '.claude/' && ok "tree-delta: .claude/ is excluded, as in the snapshot" || fail "tree-delta: lists a .claude/ path"
{ tdl code "src/my file.ts" && ! tdn "src/also spaced.ts" && ! tdn "notes dir/n x.ts"; } && ok "tree-delta: a path with spaces is compared like any other (edited listed; untouched tracked and untracked not)" || fail "tree-delta: paths with spaces mishandled: '$(printf '%s' "$TDO" | paste -sd';')'"
{ tdl code assets/a.bin && ! tdn assets/b.bin; } && ok "tree-delta: a binary file changed since the snapshot is listed, an untouched one is not" || fail "tree-delta: binary files mishandled: '$(printf '%s' "$TDO" | paste -sd';')'"
tdl code src/del.ts && ok "tree-delta: a file deleted since the snapshot is listed" || fail "tree-delta: the deleted src/del.ts is missing: '$(printf '%s' "$TDO" | paste -sd';')'"
{ tdl code src/old.ts && tdl code src/moved.ts && tdl code src/keep2.ts && tdl code src/moved2.ts; } && ok "tree-delta: a rename since the snapshot lists both paths (of a changed file and of an unchanged one)" || fail "tree-delta: a git mv since the snapshot lost a path: '$(printf '%s' "$TDO" | paste -sd';')'"
[ "$(tdsum)" = "$TDS0" ] && ok "tree-delta wrote nothing (status, index, snapshot and file list unchanged)" || fail "tree-delta changed the repo, its index or the snapshot"
TDO=$(cd "$TDR" && bash "$TD" "$TDB" "$TDX/r9" 2>/dev/null); TDRC=$?
{ [ "$TDRC" = 0 ] && [ "$(printf '%s\n' "$TDO" | head -1)" = '# no snapshot' ]; } && ok "tree-delta: a missing snapshot prints '# no snapshot' first, exit 0" || fail "tree-delta without a snapshot: rc $TDRC, first line '$(printf '%s\n' "$TDO" | head -1)'"
for kp in code:src/a.ts test:src/a.test.ts test:tests/b.py test:X.Tests/C.cs doc:docs/d.md doc:README.md code:src/keep.ts code:src/new.ts code:src/new2.ts \
          code:requirements.txt code:CMakeLists.txt code:docs/api.ts code:doc/conf.py code:src/ABTest.ts test:src/FooTest.java \
          code:openapi-spec.yaml code:src/ab-test.ts code:src/ABTests/x.ts code:src/specs/schema.ts test:src/a.spec.ts test:tests/helpers.ts \
          test:spec/a_spec.rb test:src/__tests__/a.js test:test_x.py test:foo_test.go; do
  tdl "${kp%%:*}" "${kp#*:}" && ok "tree-delta without a snapshot lists ${kp#*:} as ${kp%%:*}" || fail "tree-delta without a snapshot: no '${kp%%:*}<TAB>${kp#*:}' in '$(printf '%s' "$TDO" | paste -sd';')'"
done
[ ! -e "$TDX/r9" ] && ok "tree-delta created no snapshot folder" || fail "tree-delta created $TDX/r9"
# fix round 2: the snapshot and tree-delta list the same paths (both --no-renames), so a rename made before the
# review, staged or committed, is not reported with nothing changed since
grep -qF 'core.quotePath=false diff --no-renames --name-only' "$H/scripts/review-tree.sh" && ok "review-tree.sh snapshot lists files with --no-renames and unquoted paths" || fail "review-tree.sh snapshot lists files with rename detection (tree-delta uses --no-renames)"
sed -n '/^### The loop/,/^### Report/p' "$AR" | tr '\n' ' ' | sed 's/  */ /g' | grep -qF 'both sides list a rename as its two paths' && ok "adversarial-review.md says why the snapshot and tree-delta both use --no-renames" || fail "adversarial-review.md never says why the snapshot uses --no-renames"
TDN="$TDX/ren"; mkdir -p "$TDN/src"; git -C "$TDN" init -q; git -C "$TDN" config user.email hc@local; git -C "$TDN" config user.name harness-check
for f in b d x; do printf 'one\n' > "$TDN/src/$f.ts"; done
git -C "$TDN" add -A; git -C "$TDN" commit -qm base; TDNB=$(git -C "$TDN" rev-parse HEAD)
git -C "$TDN" mv src/d.ts src/e.ts; git -C "$TDN" commit -qm 'rename, committed before the review'; git -C "$TDN" mv src/b.ts src/c.ts
tdsnap "$TDN" "$TDNB" "$TDX/ren-r1"
TDO=$(cd "$TDN" && bash "$TD" "$TDNB" "$TDX/ren-r1" 2>/dev/null)
[ -d "$TDX/ren-r1/files" ] && [ -z "$TDO" ] && ok "tree-delta: a rename staged and one committed before the snapshot, nothing changed since: nothing listed" || fail "tree-delta right after a snapshot with renames listed: '$(printf '%s' "$TDO" | paste -sd';')'"
git -C "$TDN" mv src/x.ts src/y.ts
TDO=$(cd "$TDN" && bash "$TD" "$TDNB" "$TDX/ren-r1" 2>/dev/null)
[ "$(printf '%s\n' "$TDO" | paste -sd';')" = "$(printf 'code\tsrc/x.ts;code\tsrc/y.ts')" ] && ok "tree-delta: a rename after that snapshot lists exactly its two paths" || fail "tree-delta: a rename after the snapshot gave '$(printf '%s' "$TDO" | paste -sd';')', want src/x.ts and src/y.ts"
# readiness Task 4, fix round 2: --hunks prints the hunks of one file changed since a snapshot, so a re-check
# mutates only what the fix changed. Hunk bodies are compared without their @@ line numbers.
TDH="$TDX/hk"; mkdir -p "$TDH/src"; git -C "$TDH" init -q; git -C "$TDH" config user.email hc@local; git -C "$TDH" config user.name harness-check
seq -f 'L%g' 1 40 > "$TDH/src/h.ts"; git -C "$TDH" add -A; git -C "$TDH" commit -qm base; TDHB=$(git -C "$TDH" rev-parse HEAD)
sed -i 's/^L5$/A5/; s/^L30$/A30/' "$TDH/src/h.ts"
tdsnap "$TDH" "$TDHB" "$TDX/hk-c0"
tdh() { (cd "$TDH" && bash "$TD" --hunks "$TDHB" "$TDX/hk-c0" "$1" 2>/dev/null); }
TDHS0=$(git -C "$TDH" status --porcelain; cat "$TDX/hk-c0/tracked.sha256" "$TDX/hk-c0/untracked.sha256" 2>/dev/null)
TDO=$(tdh src/h.ts); TDRC=$?
{ [ -d "$TDX/hk-c0/files" ] && [ "$TDRC" = 0 ] && [ -z "$TDO" ]; } && ok "tree-delta --hunks: nothing changed since the snapshot prints nothing, exit 0" || fail "tree-delta --hunks with nothing changed: rc $TDRC, printed '$(printf '%s' "$TDO" | paste -sd';')'"
sed -i 's/^A30$/B30/' "$TDH/src/h.ts"
TDO=$(tdh src/h.ts)
{ [ "$(printf '%s\n' "$TDO" | grep -c '^@@ ')" = 1 ] && printf '%s' "$TDO" | grep -qx '+B30' && ! printf '%s' "$TDO" | grep -qx '+A5'; } \
  && ok "tree-delta --hunks: one hunk edited after the snapshot prints only that hunk" || fail "tree-delta --hunks after one hunk was edited printed '$(printf '%s' "$TDO" | paste -sd';')', want only the B30 hunk"
sed -i 's/^B30$/A30/; s/^L15$/L15\nI1\nI2\nI3/' "$TDH/src/h.ts"
TDO=$(tdh src/h.ts)
{ [ "$(printf '%s\n' "$TDO" | grep -c '^@@ ')" = 1 ] && printf '%s' "$TDO" | grep -qx '+I1' && ! printf '%s' "$TDO" | grep -qx '+A30'; } \
  && ok "tree-delta --hunks: a hunk unchanged but shifted by lines inserted above it is not printed" || fail "tree-delta --hunks after an insertion printed '$(printf '%s' "$TDO" | paste -sd';')', want only the inserted lines' hunk"
printf 'n1\nn2\n' > "$TDH/src/new.ts"
TDO=$(tdh src/new.ts)
{ [ "$(printf '%s\n' "$TDO" | grep -c '^@@ ')" = 1 ] && printf '%s' "$TDO" | grep -qx '+n1' && printf '%s' "$TDO" | grep -qx '+n2'; } \
  && ok "tree-delta --hunks: a file new since the snapshot prints all its hunks" || fail "tree-delta --hunks on a new file printed '$(printf '%s' "$TDO" | paste -sd';')'"
rm -f "$TDH/src/new.ts"; sed -i '/^I[123]$/d' "$TDH/src/h.ts"
# fix round 3: hunks are keyed on their base-side range plus their body, so an identical body elsewhere
# does not hide a changed hunk (I); a path in neither today's diff nor the snapshot is a usage error (J)
printf 'c1\nc2\nc3\nY\nc4\nc5\nc6\n' > "$TDX/hk-blk"; { cat "$TDX/hk-blk"; seq -f 'F%g' 1 10; cat "$TDX/hk-blk"; } > "$TDH/src/two.ts"
git -C "$TDH" add src/two.ts; git -C "$TDH" commit -qm 'two identical blocks'; TDHB2=$(git -C "$TDH" rev-parse HEAD)
awk 'NR==4{print "Y1"; next} {print}' "$TDH/src/two.ts" > "$TDX/hk-two" && cat "$TDX/hk-two" > "$TDH/src/two.ts"
tdsnap "$TDH" "$TDHB2" "$TDX/hk-two-c0"
awk 'NR==21{print "Y1"; next} {print}' "$TDH/src/two.ts" > "$TDX/hk-two" && cat "$TDX/hk-two" > "$TDH/src/two.ts"
TDO=$(cd "$TDH" && bash "$TD" --hunks "$TDHB2" "$TDX/hk-two-c0" src/two.ts 2>/dev/null)
{ [ "$(printf '%s\n' "$TDO" | grep -c '^@@ ')" = 1 ] && printf '%s' "$TDO" | grep -q '^@@ -18,7 '; } \
  && ok "tree-delta --hunks: the same change in a second identical block is printed (hunks keyed on their base range)" || fail "tree-delta --hunks on the second identical block printed '$(printf '%s' "$TDO" | paste -sd';')', want only the hunk at -18,7"
git -C "$TDH" reset -q --hard "$TDHB"; sed -i 's/^L5$/A5/; s/^L30$/A30/' "$TDH/src/h.ts"
TDE=$(cd "$TDH" && bash "$TD" --hunks "$TDHB" "$TDX/hk-c0" src/typo.ts 2>&1 >/dev/null); TDRC=$?
{ [ "$TDRC" = 2 ] && [ "$(printf '%s\n' "$TDE" | grep -c .)" = 1 ]; } && ok "tree-delta --hunks: a path in neither today's diff nor the snapshot is a usage error (one stderr line, exit 2)" || fail "tree-delta --hunks on a path it cannot resolve: rc $TDRC, stderr '$TDE'"
[ "$(git -C "$TDH" status --porcelain; cat "$TDX/hk-c0/tracked.sha256" "$TDX/hk-c0/untracked.sha256" 2>/dev/null)" = "$TDHS0" ] \
  && ok "tree-delta --hunks wrote nothing (status and snapshot unchanged)" || fail "tree-delta --hunks changed the tree or the snapshot"
(cd "$TDH" && bash "$TD" --hunks "$TDHB" "$TDX/hk-c0" >/dev/null 2>&1); [ $? = 2 ] && ok "tree-delta --hunks without a file: exit 2" || fail "tree-delta --hunks without a file did not exit 2"
rm -rf "$TDX"
# the readiness agent (Task 3): finds the reviewed tree, runs tree-delta, dispatches the prover, writes its file
RDA="$AG/readiness.md"; RDG="$H/guides/readiness.md"; RDC="$H/commands/readiness.md"
if [ -f "$RDA" ]; then ok "agents/readiness.md exists"; else fail "agents/readiness.md is missing"; fi
[ "$(tools_of "$RDA" 2>/dev/null)" = "Read, Grep, Glob, Bash, Write, Agent" ] && ok "readiness tools are exactly Read, Grep, Glob, Bash, Write, Agent" || fail "readiness tools are '$(tools_of "$RDA" 2>/dev/null)', want 'Read, Grep, Glob, Bash, Write, Agent'"
[ "$(model_of "$RDA" 2>/dev/null)" = claude-opus-5-5 ] && ok "readiness model claude-opus-5-5" || fail "readiness model is '$(model_of "$RDA" 2>/dev/null)'"
{ [ -f "$RDA" ] && ! fm "$RDA" | grep -q '^omitClaudeMd:'; } && ok "readiness has no omitClaudeMd" || fail "readiness is missing or has omitClaudeMd"
RDT=$(tr '\n' ' ' 2>/dev/null < "$RDA" | sed 's/  */ /g')
for tok in 'scripts/tree-delta.sh' 'subagent_type: "test-prover"' 'source_tree' 'mode: flow | standalone' 'branch:' '# no snapshot' 'guides/readiness.md' \
           'in one message' 'dispatches no hunter' 'never edits a product file' 'Write only your readiness file'; do
  printf '%s' "$RDT" | grep -qF -- "$tok" && ok "readiness.md names '$tok'" || fail "readiness.md never names '$tok'"
done
printf '%s' "$RDT" | grep -qF 'subagent_type: "adversarial-reviewer"' && fail "readiness.md dispatches a hunter" || ok "readiness.md never dispatches adversarial-reviewer"
# fix round 1: one way to run the script (M7); the reply is the status block alone, the note inside it (M3);
# only a finished review counts (M4), the rule in the guide, the agent pointing at it
sed -n 's/^description: //p' "$RDA" 2>/dev/null | grep -qF 'ends with a readiness note' && fail "readiness.md description says it ends with a readiness note (the note is inside the status block)" || ok "readiness.md description puts the readiness note in the status block, not after it"
RDB=$(sed -n '/^## Boundaries/,/^## Procedure/p' "$RDA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
{ printf '%s' "$RDB" | grep -qF 'cd <source_tree> && bash <session root>/.claude/scripts/tree-delta.sh' && ! printf '%s' "$RDB" | grep -qF '`bash .claude/scripts/tree-delta.sh`'; } \
  && ok "readiness.md § Boundaries names the step-5 form of tree-delta.sh only" || fail "readiness.md § Boundaries names another way of running tree-delta.sh than step 5's"
RDO=$(sed -n '/^## Output/,$p' "$RDA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
{ printf '%s' "$RDO" | grep -qF 'Your reply is the status block only' && printf '%s' "$RDO" | grep -qF '`note: |`' && ! printf '%s' "$RDT" | grep -qF 'reply with the readiness note'; } \
  && ok "readiness.md: the reply is the status block only, the note inside its note: |" || fail "readiness.md: the reply still prints the readiness note outside the status block"
sed -n '/^3\. \*\*The reviewed tree/,/^4\. /p' "$RDA" 2>/dev/null | tr '\n' ' ' | grep -qF 'guide § The checks, `The reviewed tree`' \
  && ok "readiness.md step 3 points at the guide's reviewed-tree rule" || fail "readiness.md step 3 does not point at guide § The checks, The reviewed tree"
# readiness Task 3: the case file names its branch, so the readiness agent finds the review of this branch.
# (Moved here from § 5f by the final review, M6: right under Task 1's lines it made reverting Task 1 conflict.)
sed -n '/^## Case file/,/^## Tool/p' "$AR" 2>/dev/null | grep -qE '^  branch: ' \
  && ok "adversarial-review.md: the case-file state block has branch:" || fail "adversarial-review.md: the case-file state block lacks branch:"
sed -n '/^### Before the first round/,/^### A round/p' "$AR" 2>/dev/null | tr '\n' ' ' | grep -qF '`branch:`' \
  && ok "adversarial-review.md § Before the first round writes branch: into the new case file" || fail "adversarial-review.md § Before the first round never writes branch:"
# the guide: injected whole, so it holds every shape once
check "guides/readiness.md exists" test -f "$RDG"
RDGB=$(wc -c < "$RDG" 2>/dev/null || echo 0); RDGB=${RDGB// /}
{ [ -f "$RDG" ] && [ "$RDGB" -le 8500 ]; } && ok "guides/readiness.md is $RDGB bytes, within its 8,500 ceiling" || fail "guides/readiness.md is missing or $RDGB bytes, over its 8,500 ceiling"
grep -qx 'readiness:' "$RDG" 2>/dev/null && ok "guides/readiness.md: the readiness block is keyed 'readiness:'" || fail "guides/readiness.md has no block keyed 'readiness:'"
RDGT=$(tr '\n' ' ' 2>/dev/null < "$RDG" | sed 's/  */ /g')
for tok in '.claude/runs/YYYY-MM-DD-readiness-<slug>.md' 'never `state:`' 'agent: readiness' 'status: READY | FINDINGS | BLOCKED' 'dispatched: <n>' \
           '{id, check, severity, file, line, issue, evidence, state}' 'ran | skipped' 'no Tests command' 'no prover recipe' 'measurement lock' 'baseline tests fail' \
           '`P<n>`' '`R<n>`' '## Re-check' 'fixed: [' 'readiness.max_iter' '## Readiness note'; do
  printf '%s' "$RDGT" | grep -qF -- "$tok" && ok "guides/readiness.md holds '$tok'" || fail "guides/readiness.md lacks '$tok'"
done
RDGR=$(sed -n '/^\*\*The reviewed tree\.\*\*/,/^## /p' "$RDG" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
for tok in 'holds `## Final`' 'An unfinished case file is not used' 'falls back to the newest finished one' 'unfinished review was skipped (its path and round)' 'ended `REVIEWED` with findings unfixed'; do
  printf '%s' "$RDGR" | grep -qF -- "$tok" && ok "guides/readiness.md § The reviewed tree: '$tok'" || fail "guides/readiness.md § The reviewed tree lacks '$tok'"
done
RDGS=$(sed -n '/^## Status block/,/^## Readiness note/p' "$RDG" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
printf '%s' "$RDGS" | grep -qF 'The reply is this block only' && ok "guides/readiness.md § Status block: the reply is the block only (the note lives in note: |)" || fail "guides/readiness.md § Status block does not say the reply is the block only"
for a in readiness test-prover; do
  node -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit(JSON.stringify(m[process.argv[2]])===JSON.stringify(["guides/readiness.md"])?0:1)' "$RCM" "$a" \
    && ok "role-context.json maps $a to [\"guides/readiness.md\"]" || fail "role-context.json: $a is not mapped to [\"guides/readiness.md\"]"
done
RDROW=$(sed -n '/^## Knob table$/,/^## /p' "$TH" 2>/dev/null | grep -E '^\| `readiness`')
{ [ -n "$RDROW" ] && [ "$(printf '%s\n' "$RDROW" | trim_cell 3)$(printf '%s\n' "$RDROW" | trim_cell 4)$(printf '%s\n' "$RDROW" | trim_cell 5)" = 111 ] && [ "$(printf '%s\n' "$RDROW" | trim_cell 6)" != "—" ]; } \
  && ok "knob table: readiness is a singleton with a reason" || fail "knob table: no singleton row with a reason for readiness: '$RDROW'"
# the command: a thin dispatch in standalone mode, fixes on unless --no-fix (Task 4)
check "commands/readiness.md exists" test -f "$RDC"
RDCT=$(tr '\n' ' ' 2>/dev/null < "$RDC" | sed 's/  */ /g')
for tok in 'subagent_type: "readiness"' 'mode: standalone' '--base=<ref>' '--no-fix' 'fix: no' 'fix: yes' '`reviewer.md` § Procedure step 1 does' \
           "Print the agent's status block" 'base: <sha> (merge-base with <ref>)'; do
  printf '%s' "$RDCT" | grep -qF -- "$tok" && ok "commands/readiness.md names '$tok'" || fail "commands/readiness.md never names '$tok'"
done
printf '%s' "$RDCT" | grep -qF 'not built yet' && fail "commands/readiness.md still runs fix mode as --no-fix (not built yet)" || ok "commands/readiness.md runs fix mode"
# the fix loop (Task 4): the guide holds what the agent needs (the re-check, the standalone fix); the lead's
# side lives in ai-workflow.md § Procedure step 7. One home per fact.
RDGF=$(awk '/^## /{f=($0=="## Standalone fix");next} f' "$RDG" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
for tok in 'fix: yes' 'fresh `coder`' '`FIX FROM READINESS`' 're-checks' 'readiness.max_iter' '/adversarial-review' 'never starts hunters' 'never sent to Coder'; do
  printf '%s' "$RDGF" | grep -qF -- "$tok" && ok "guides/readiness.md § Standalone fix: '$tok'" || fail "guides/readiness.md § Standalone fix lacks '$tok'"
done
printf '%s' "$RDGT" | grep -qF 'fix: yes | no' && ok "guides/readiness.md § The brief: fix: yes | no" || fail "guides/readiness.md § The brief lacks 'fix: yes | no'"
for tok in 'gate_iter' 'touched only tests and docs' 'the lead adds'; do
  printf '%s' "$RDGT" | grep -qF -- "$tok" && fail "guides/readiness.md states the lead's rule '$tok' (its home is ai-workflow.md § Procedure step 7)" || ok "guides/readiness.md leaves '$tok' to ai-workflow.md"
done
RDAB=$(sed -n '/^## Boundaries/,/^## Procedure/p' "$RDA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
{ printf '%s' "$RDAB" | grep -qF '`coder` only with `fix: yes`' && ! printf '%s' "$RDAB" | grep -qF 'no judge and no Coder'; } \
  && ok "readiness.md § Boundaries: coder only with fix: yes" || fail "readiness.md § Boundaries does not allow coder with fix: yes (or still forbids every Coder)"
# real run (Task 4): a background dispatch let readiness end its turn before the prover replied, and it
# handed back BLOCKED; its checkers and its Coder go out in the foreground, so the reply is the call's result
RDA4=$(sed -n '/^4\. \*\*Dispatch/,/^5\. /p' "$RDA" 2>/dev/null | tr '\n' ' ')
RDAF=$(sed -n '/^\*\*Fix\*\*/,/^## /p' "$RDA" 2>/dev/null | tr '\n' ' ')
for sec in RDA4 RDAF; do
  printf '%s' "${!sec}" | grep -qF 'run_in_background: false' && ok "readiness.md ${sec#RDA}: dispatches in the foreground (run_in_background: false)" || fail "readiness.md ${sec#RDA}: no foreground dispatch (a background one ends its turn before the reply)"
done
printf '%s' "$RDCT" | grep -qF 'run_in_background: false' && ok "commands/readiness.md dispatches readiness in the foreground" || fail "commands/readiness.md does not dispatch readiness in the foreground"
RDGC=$(awk '/^## /{f=($0=="## Re-check");next} f' "$RDG" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
for tok in '`recheck:`' 'own mutant' 'only when that mutant is now `killed`' '`since:`' 'Fresh mutants go only on the hunks `tree-delta.sh --hunks` prints against `since`' \
           '`never-fails` is judged only for a test the fix added or changed whose input drives a mutant of this pass'; do
  printf '%s' "$RDGC" | grep -qF -- "$tok" && ok "guides/readiness.md § Re-check: '$tok'" || fail "guides/readiness.md § Re-check lacks '$tok'"
done
printf '%s' "$RDGT" | grep -qF 'It is the only file the agent writes' && fail "guides/readiness.md still says the readiness file is all the agent writes (it keeps snapshots)" || ok "guides/readiness.md names the agent's snapshots beside its file"
printf '%s' "$RDGT" | grep -qF '<stem>/c<iteration>/' && ok "guides/readiness.md names the snapshot folder <stem>/c<iteration>/" || fail "guides/readiness.md never names the snapshot folder <stem>/c<iteration>/"
{ printf '%s' "$RDGT" | grep -qF 'fixed: [<ids>]' && printf '%s' "$RDGT" | grep -qF 'changed_files: [<paths>]'; } && ok "guides/readiness.md § The brief: a flow resume carries fixed: and changed_files:" || fail "guides/readiness.md § The brief lacks 'fixed: [<ids>]' and 'changed_files: [<paths>]' for a flow resume"
printf '%s' "$RDGT" | grep -qF 'readiness_file: <path>' && ok "guides/readiness.md § The brief: readiness_file (a flow resume continues the file)" || fail "guides/readiness.md § The brief lacks 'readiness_file: <path>'"
TPA="$AG/test-prover.md"
TPB=$(sed -n '/^## The brief/,/^## Before anything runs/p' "$TPA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
for tok in '`recheck`' '{id, mutant}' '`focus_tests`' 'its own mutant first' '`since`' 'tree-delta.sh --hunks'; do
  printf '%s' "$TPB" | grep -qF -- "$tok" && ok "test-prover.md § The brief: '$tok'" || fail "test-prover.md § The brief lacks '$tok'"
done
grep -qF 'rechecked: []' "$TPA" 2>/dev/null && ok "test-prover status block carries rechecked: []" || fail "test-prover status block lacks 'rechecked: []'"
TP6=$(sed -n '/^6\. \*\*Tests that never fail/,/^7\. /p' "$TPA" | tr '\n' ' ' | sed 's/  */ /g')
for tok in '`focus_tests`' '(a)' '(b)' '(c)' '--hunks' 'not re-assessed this pass' 'never into `findings`'; do
  printf '%s' "$TP6" | grep -qF -- "$tok" && ok "test-prover step 6 (never-fails): '$tok'" || fail "test-prover step 6 (never-fails) lacks '$tok'"
done
sed -n '/^## The one rule/,/^## The brief/p' "$TPA" | tr '\n' ' ' | grep -qF 'tree-delta.sh --hunks' && ok "test-prover's one rule allows tree-delta.sh --hunks (it writes nothing)" || fail "test-prover's one rule does not list tree-delta.sh --hunks among its reads"
printf '%s' "$RDA4" | grep -qF '`recheck:`' && ok "readiness.md step 4 passes recheck: on a re-check" || fail "readiness.md step 4 never passes recheck:"
printf '%s' "$RDA4" | grep -qF '`since:`' && ok "readiness.md step 4 passes since: (the previous check's snapshot)" || fail "readiness.md step 4 never passes since:"
# fix round 3 (L): since is the snapshot of the last check whose prover ran; none, a first check
printf '%s' "$RDT" | grep -qF 'the last check whose prover `ran`' && ok "readiness.md: since is the last check whose prover ran" || fail "readiness.md: since is not tied to the last check whose prover ran"
printf '%s' "$RDGC" | grep -qF 'the last check whose prover ran' && ok "guides/readiness.md § Re-check: since is the last check whose prover ran" || fail "guides/readiness.md § Re-check: since is not the last check whose prover ran"
grep -qF '{check: prover, result: ran | skipped, reason: null, since: ' "$RDG" && ok "guides/readiness.md block: the prover check records the snapshot it used (since)" || fail "guides/readiness.md block: the prover check does not record its since"
printf '%s' "$TPB" | grep -qF 'Absent, the pass is a first check' && ok "test-prover § The brief: without since, a first check" || fail "test-prover § The brief: no rule for an absent since"
{ printf '%s' "$RDT" | grep -qF '.claude/runs/<readiness file stem>/c<iteration>/' && printf '%s' "$RDT" | grep -qF 'guides/adversarial-review.md` § The loop step 5' && printf '%s' "$RDT" | grep -qF 'review-tree.sh --tree <source_tree> snapshot' && ! grep -qF 'xargs -0 -r sha256sum' "$RDA"; } \
  && ok "readiness.md takes a snapshot per check at c<iteration>/, with the gate's script (no copy of its commands)" || fail "readiness.md takes no per-check snapshot, or copies the gate's snapshot commands"
printf '%s' "$RDB" | grep -qF 'and its snapshots' && ok "readiness.md § Boundaries allows its snapshots" || fail "readiness.md § Boundaries does not allow writing its snapshots"
printf '%s' "$RDT" | grep -qF 'the brief'"'"'s `fixed:` and `changed_files:`' && ok "readiness.md step 1: a flow resume re-checks with the brief's fixed: and changed_files:" || fail "readiness.md step 1: a flow resume lacks the brief's changed_files:"
printf '%s' "$RDT" | grep -qF 'survivor of the same kind on the same hunk' && fail "readiness.md still marks a P id fixed without re-applying its mutant" || ok "readiness.md no longer marks a P id fixed by 'no survivor of the same kind'"
for tok in 'subagent_type: "coder"' 'guide § Standalone fix'; do
  printf '%s' "$RDT" | grep -qF -- "$tok" && ok "readiness.md names '$tok'" || fail "readiness.md never names '$tok'"
done
printf '%s' "$RDCT" | grep -qF 'list the open findings' && fail "commands/readiness.md still restates the findings (invites paraphrase)" || ok "commands/readiness.md does not restate the agent's reply"
# the fact checker (Task 5): reads what the diff's docs and comments claim and checks it against this tree
# and the related repos' remote-tracking refs, which the readiness agent fetches first. Read-only: the
# Bash gate (§ 2i) holds it to read-only git, and it never fetches.
FCA="$AG/fact-checker.md"
if [ -f "$FCA" ]; then ok "agents/fact-checker.md exists"; else fail "agents/fact-checker.md is missing"; fi
[ "$(tools_of "$FCA" 2>/dev/null)" = "Read, Grep, Glob, Bash" ] && ok "fact-checker tools are exactly Read, Grep, Glob, Bash" || fail "fact-checker tools are '$(tools_of "$FCA" 2>/dev/null)', want 'Read, Grep, Glob, Bash'"
[ "$(model_of "$FCA" 2>/dev/null)" = claude-opus-5-5 ] && ok "fact-checker model claude-opus-5-5" || fail "fact-checker model is '$(model_of "$FCA" 2>/dev/null)'"
{ [ -f "$FCA" ] && ! fm "$FCA" | grep -q '^omitClaudeMd:'; } && ok "fact-checker has no omitClaudeMd" || fail "fact-checker is missing or has omitClaudeMd"
FCT=$(tr '\n' ' ' 2>/dev/null < "$FCA" | sed 's/  */ /g')
for tok in 'guides/readiness.md' 'git -C <path> show origin/<branch>:<file>' 'never fetches' 'RAN | SKIPPED' 'true | false | stale | unverified' 'about: this | <repo name>' \
           'read_at' 'label' 'rules/research-discipline.md' 'F1' 'check: facts' 'kind: note' 'severity: minor' 'no related repos' 'downstream' \
           'the date of `origin/<branch>`' 'never `BLOCKED` for a related repo' 'fetch: ok | failed | missing' 'claims: []' 'findings: []' 'notes: []' 'repos: []'; do
  printf '%s' "$FCT" | grep -qF -- "$tok" && ok "fact-checker.md names '$tok'" || fail "fact-checker.md never names '$tok'"
done
# real run (Task 5): the fixture's own .claude/ edits reached the checker's diff; it reads the lines readiness does
printf '%s' "$FCT" | grep -qF "git -C <source_tree> diff <base> -- . <exclude>" && ok "fact-checker reads the diff without what its brief excludes, as readiness step 2 does" || fail "fact-checker's diff includes .claude/ (readiness step 2 leaves it out)"
# fix round 1: a re-checked line answers in rechecked only (I2); stale may be the diff itself (M3); a recheck line
# that is gone is verdict gone, and readiness fixes that id (M4); BLOCKED in the template, malformed brief only (M7)
FCF=$(sed -n '/^## Findings/,/^## Output/p' "$FCA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
printf '%s' "$FCF" | grep -qF 'gets its verdict in `rechecked` only, never a new finding' && ok "fact-checker § Findings: a re-checked line gets its verdict in rechecked only" || fail "fact-checker § Findings: a re-checked line can still give a new finding"
for tok in 'the diff itself (`working tree`)' 'verdict: gone' 'matched by its claim text' 'status: RAN | SKIPPED | BLOCKED' 'grep <pattern> origin/<branch>'; do
  printf '%s' "$FCT" | grep -qF -- "$tok" && ok "fact-checker.md names '$tok'" || fail "fact-checker.md never names '$tok'"
done
for tok in 'says `true` or `gone`' 'git -C <path> rev-parse --show-toplevel' 'resolved to an absolute path' 'with its `block_reason`, the other checks still recorded, as for the prover'; do
  printf '%s' "$RDT" | grep -qF -- "$tok" && ok "readiness.md names '$tok'" || fail "readiness.md never names '$tok'"
done
printf '%s' "$RDT" | grep -qF 'rev-parse --git-dir' && fail "readiness.md still takes rev-parse --git-dir as the repo test (it passes inside any enclosing repo)" || ok "readiness.md no longer tests a related path with rev-parse --git-dir"
printf '%s' "$FCT" | grep -qF 'its line is gone' && fail "fact-checker.md still says 'its line is gone' instead of verdict gone" || ok "fact-checker.md has no ownerless 'its line is gone'"
printf '%s' "$FCT" | grep -qF 'core.hooksPath=/dev/null fetch' && fail "fact-checker.md carries the fetch line (only the readiness agent fetches)" || ok "fact-checker.md never runs the fetch itself"
# the readiness agent fetches each related repo once, with the exact line, and passes each result on
RDF='git -C <path> -c core.hooksPath=/dev/null fetch origin <branch>'
for tok in "$RDF" 'once per related repo' 'subagent_type: "fact-checker"' 'fetch: ok | failed | missing' 'read_at' 'facts: ran' \
           'a missing repo or a failed fetch never makes the status `BLOCKED`' 'never a finding'; do
  printf '%s' "$RDT" | grep -qF -- "$tok" && ok "readiness.md names '$tok'" || fail "readiness.md never names '$tok'"
done
printf '%s' "$RDB" | grep -qF -- "$RDF" && ok "readiness.md § Boundaries allows the fetch line" || fail "readiness.md § Boundaries does not allow the fetch line"
printf '%s' "$RDAB" | grep -qF '`fact-checker`' && ok "readiness.md § Boundaries: Agent names fact-checker" || fail "readiness.md § Boundaries: Agent does not name fact-checker"
printf '%s' "$RDA4" | grep -qF 'subagent_type: "fact-checker"' && ok "readiness.md step 4 dispatches fact-checker with the prover, in the foreground" || fail "readiness.md step 4 does not dispatch fact-checker"
# the fetch line itself, run as readiness.md writes it: it moves origin/<branch> and nothing else, runs no
# hook of the related repo (a reference-transaction hook fires on a plain fetch: the control), and when the
# path is broken or the remote is gone it fails while origin/<branch> stays readable for its date
FX5=$(mktemp -d); FXG() { git -c user.email=hc@local -c user.name=harness-check "$@"; }
git init -q --bare -b main "$FX5/o.git"; FXG clone -q "$FX5/o.git" "$FX5/up" 2>/dev/null
printf 'see src/old.js\n' > "$FX5/up/README.md"; mkdir -p "$FX5/up/src"; printf 'x\n' > "$FX5/up/src/old.js"
FXG -C "$FX5/up" add -A; FXG -C "$FX5/up" commit -qm base; FXG -C "$FX5/up" push -q origin HEAD:main 2>/dev/null
FXG clone -q "$FX5/o.git" "$FX5/rel" 2>/dev/null
printf '#!/bin/sh\necho ran >> "%s/hook-ran"\n' "$FX5" > "$FX5/rel/.git/hooks/reference-transaction"; chmod +x "$FX5/rel/.git/hooks/reference-transaction"
FXG -C "$FX5/up" rm -q src/old.js; FXG -C "$FX5/up" commit -qm 'remove src/old.js'; FXG -C "$FX5/up" push -q origin HEAD:main 2>/dev/null
FXHEAD=$(git -C "$FX5/rel" rev-parse HEAD); FXSUM=$(cd "$FX5/rel" && find . -path ./.git -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 sha1sum | sha1sum)
FXLINE=$(grep -o 'git -C <path> -c core.hooksPath=/dev/null fetch origin <branch>' "$RDA" 2>/dev/null | head -1)
fxrun() { local l="${FXLINE//<path>/$1}"; l="${l//<branch>/main}"; bash -c "$l" >/dev/null 2>&1; }
if [ -n "$FXLINE" ]; then
  fxrun "$FX5/rel"; FXRC=$?
  { [ "$FXRC" = 0 ] && [ "$(git -C "$FX5/rel" rev-parse origin/main)" = "$(git -C "$FX5/o.git" rev-parse main)" ]; } && ok "fetch line: origin/main moves to the remote's newest commit" || fail "fetch line: exit $FXRC, origin/main not at the remote's main"
  { [ "$(git -C "$FX5/rel" rev-parse HEAD)" = "$FXHEAD" ] && [ "$(cd "$FX5/rel" && find . -path ./.git -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 sha1sum | sha1sum)" = "$FXSUM" ] && [ -f "$FX5/rel/src/old.js" ]; } \
    && ok "fetch line: HEAD and the working tree of the related repo are unchanged" || fail "fetch line changed HEAD or the related repo's working tree"
  [ ! -e "$FX5/hook-ran" ] && ok "fetch line: the related repo's hooks do not run" || fail "fetch line ran the related repo's reference-transaction hook"
  { ! git -C "$FX5/rel" show origin/main:src/old.js >/dev/null 2>&1 && [ "$(git -C "$FX5/rel" log -1 --format=%s origin/main -- src/old.js)" = 'remove src/old.js' ]; } \
    && ok "fetch line: the removal is readable at origin/main (path gone, its commit found)" || fail "fetch line: origin/main does not show the removal"
  FXG -C "$FX5/up" commit -q --allow-empty -m later; FXG -C "$FX5/up" push -q origin HEAD:main 2>/dev/null
  git -C "$FX5/rel" fetch -q origin main 2>/dev/null; [ -e "$FX5/hook-ran" ] && ok "control: a plain fetch runs that hook" || fail "control: a plain fetch did not run the hook (the fixture proves nothing)"
  git -C "$FX5/rel" remote set-url origin "$FX5/gone.git"
  fxrun "$FX5/rel"; FXRC=$?
  { [ "$FXRC" != 0 ] && git -C "$FX5/rel" log -1 --format=%cs origin/main 2>/dev/null | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'; } \
    && ok "fetch line: a gone remote fails, origin/main's date still reads" || fail "fetch line: a gone remote exited $FXRC, or origin/main's date is unreadable"
  fxrun "$FX5/missing"; [ $? != 0 ] && ok "fetch line: a missing path fails" || fail "fetch line: a missing path exited 0"
  # fix round 1 (Minor 5): a path inside a repo but not its root passes rev-parse --git-dir; the toplevel test
  # readiness.md names (rev-parse --show-toplevel against the realpath) calls it missing, and passes the root
  fxtop() { [ "$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" = "$(realpath "$1" 2>/dev/null)" ]; }
  { git -C "$FX5/rel/src" rev-parse --git-dir >/dev/null 2>&1 && ! fxtop "$FX5/rel/src" && fxtop "$FX5/rel" && ! fxtop "$FX5/missing"; } \
    && ok "related path test: a folder inside a repo is missing (--git-dir would pass it), the repo root passes, a missing path is missing" || fail "related path test: show-toplevel vs realpath does not tell a nested folder from the repo root"
else
  fail "readiness.md has no fetch line to run"
fi
rm -rf "$FX5"
# the guide carries the facts check in its table and ids; the shapes live in the agent file
RDGB=$(wc -c < "$RDG" 2>/dev/null || echo 0); RDGB=${RDGB// /}
{ [ -f "$RDG" ] && [ "$RDGB" -le 8500 ]; } && ok "guides/readiness.md is $RDGB bytes after the facts check, within 8,500" || fail "guides/readiness.md is $RDGB bytes, over its 8,500 ceiling"
RDGT=$(tr '\n' ' ' 2>/dev/null < "$RDG" | sed 's/  */ /g')
for tok in '| `facts` | `fact-checker` |' '`F<n>`' '{check: facts, result: ran | skipped'; do
  printf '%s' "$RDGT" | grep -qF -- "$tok" && ok "guides/readiness.md holds '$tok'" || fail "guides/readiness.md lacks '$tok'"
done
node -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit(JSON.stringify(m["fact-checker"])===JSON.stringify(["guides/readiness.md"])?0:1)' "$RCM" \
  && ok "role-context.json maps fact-checker to [\"guides/readiness.md\"]" || fail "role-context.json: fact-checker is not mapped to [\"guides/readiness.md\"]"
FCROW=$(sed -n '/^## Knob table$/,/^## /p' "$TH" 2>/dev/null | grep -E '^\| `fact-checker`')
{ [ -n "$FCROW" ] && [ "$(printf '%s\n' "$FCROW" | trim_cell 3)$(printf '%s\n' "$FCROW" | trim_cell 4)$(printf '%s\n' "$FCROW" | trim_cell 5)" = 111 ] && [ "$(printf '%s\n' "$FCROW" | trim_cell 6)" != "—" ]; } \
  && ok "knob table: fact-checker is a singleton with a reason" || fail "knob table: no singleton row with a reason for fact-checker: '$FCROW'"
if [ "$H" = "$ROOT/core" ]; then
  PTJ=$(sed -n '/^```json harness$/,/^```$/p' "$ROOT/project-template/project.md" | sed '1d;$d')
  printf '%s' "$PTJ" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);process.exit("related_repos" in j&&j.related_repos===null?0:1)})' 2>/dev/null \
    && ok "project template: harness key related_repos, null" || fail "project template: the json harness block lacks \"related_repos\": null"
  PTT=$(tr '\n' ' ' < "$ROOT/project-template/project.md")
  for tok in '`related_repos`' '[{"name", "path", "branch"}]' 'fetch origin <branch>'; do
    printf '%s' "$PTT" | grep -qF -- "$tok" && ok "project template names '$tok' beside the key" || fail "project template never names '$tok'"
  done
fi
# the index (Task 6): CLAUDE.md lists the three agents, /readiness and the guide; the new rows raised its
# ceiling from 6,500 to 7,000 bytes, once (§ 5m holds the check; this pins the value)
RDAROW=$(sed -n '/^## Agents and commands$/,/^## /p' "$H/CLAUDE.md" | grep -E '^\|.*`/readiness`' | head -1)
RDGROW=$(grep -F '| [readiness.md](./guides/readiness.md) |' "$H/CLAUDE.md" | head -1)
for a in readiness test-prover fact-checker; do
  printf '%s\n' "$RDAROW" | trim_cell 3 | grep -qE "(^|[ ,(])$a([ ,):]|$)" && ok "CLAUDE.md agents table: the /readiness row lists $a" || fail "CLAUDE.md agents table: no row with /readiness listing $a: '$RDAROW'"
  printf '%s\n' "$RDGROW" | trim_cell 3 | grep -qE "(^|[ ,(])$a([ ,):]|$)" && ok "CLAUDE.md guides table: the readiness.md row names $a" || fail "CLAUDE.md guides table: no readiness.md row naming $a: '$RDGROW'"
done
printf '%s\n' "$RDAROW" | trim_cell 4 | grep -qF '`/readiness`' && ok "CLAUDE.md agents table: /readiness is in the entry-points cell" || fail "CLAUDE.md agents table: /readiness is not an entry point: '$RDAROW'"
printf '%s\n' "$RDGROW" | trim_cell 3 | grep -qF '`/readiness`' && ok "CLAUDE.md guides table: the readiness.md row names /readiness" || fail "CLAUDE.md guides table: the readiness.md row does not name /readiness: '$RDGROW'"
[ "$CLAUDE_MD_MAX" = 7000 ] && ok "CLAUDE.md ceiling is 7,000 bytes (raised from 6,500 for the readiness rows)" || fail "CLAUDE.md ceiling is $CLAUDE_MD_MAX, want 7000 (§ 5m)"
HMRC=$(sed -n '/^## Role context$/,/^## /p' "$HM" | tr '\n' ' ')
for tok in '`readiness`' '`test-prover`' '`fact-checker`' '`guides/readiness.md`'; do
  printf '%s' "$HMRC" | grep -qF -- "$tok" && ok "harness-maintenance.md § Role context names $tok" || fail "harness-maintenance.md § Role context never names $tok"
done
printf '%s' "$HMRC" | sed 's/\. /.\n/g' | grep -F '`fact-checker`' | grep -qF '`omitClaudeMd`' && ok "harness-maintenance.md § Role context: the sentence naming the readiness roles says how they stand to omitClaudeMd" || fail "harness-maintenance.md § Role context: the readiness roles sit in the omitClaudeMd paragraph without saying they do not set it"
sed -n 's/^description: //p' "$RDC" | grep -qiE '\bdocs?\b' && ok "commands/readiness.md description names the facts check (the diff's docs)" || fail "commands/readiness.md description never mentions the docs check"
if [ "$H" = "$ROOT/core" ]; then
  grep -qF '`/readiness`' "$ROOT/README.md" && ok "README.md describes /readiness" || fail "README.md never names /readiness"
  # fix round 1: a fresh Coder is /readiness's; in the flows the team's Coder fixes (ai-workflow.md step 7)
  RMRB=$(sed -n '/^- \*\*Readiness:\*\*/,/^\(- \*\*\|$\)/p' "$ROOT/README.md" | sed '$d' | tr '\n' ' ')
  { printf '%s' "$RMRB" | grep -qF "team's Coder" && ! printf '%s' "$RMRB" | sed 's/.*`\/feature-flow`//' | grep -qF 'fresh Coder'; } \
    && ok "README.md readiness bullet: a fresh Coder only for /readiness, the team's Coder in the flows" || fail "README.md readiness bullet: says a fresh Coder fixes in the flows, or never names the team's Coder: '$RMRB'"
fi
# final review (2026-12-11): the rulings of the whole-branch review, each pinned where it lives
RDT=$(tr '\n' ' ' 2>/dev/null < "$RDA" | sed 's/  */ /g'); TPT=$(tr '\n' ' ' 2>/dev/null < "$TPA" | sed 's/  */ /g')
FCT=$(tr '\n' ' ' 2>/dev/null < "$FCA" | sed 's/  */ /g'); RDGT=$(tr '\n' ' ' 2>/dev/null < "$RDG" | sed 's/  */ /g')
rdsec() { sed -n "/$1/,/$2/p" "$3" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g'; }   # rdsec <from> <to> <file>: one line, spaces squeezed
RDA1=$(rdsec '^1\. \*\*Brief' '^2\. ' "$RDA"); RDA3=$(rdsec '^3\. \*\*The reviewed tree' '^4\. ' "$RDA"); RDA4=$(rdsec '^4\. \*\*Dispatch' '^5\. ' "$RDA")
RDA5=$(rdsec '^5\. \*\*The delta check' '^6\. ' "$RDA"); RDA6=$(rdsec '^6\. \*\*Wait' '^7\. ' "$RDA"); RDA8=$(rdsec '^8\. \*\*Report' '^\*\*Re-check' "$RDA")
RDAR=$(rdsec '^\*\*Re-check\.\*\*' '^\*\*Fix\*\*' "$RDA"); RDAF=$(rdsec '^\*\*Fix\*\*' '^## Output' "$RDA")
RDGC=$(awk '/^## /{f=($0=="## Re-check");next} f' "$RDG" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
RDGS=$(rdsec '^## Status block' '^## Readiness note' "$RDG"); RDGR=$(rdsec '^\*\*The reviewed tree\.\*\*' '^## ' "$RDG")
TPB=$(rdsec '^## The brief' '^## Before anything runs' "$TPA"); TPP=$(rdsec '^## Procedure' '^## Findings' "$TPA"); TPO=$(sed -n '/^## Output/,$p' "$TPA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
rdpin() { # rdpin <label> <text> <token>...: each token is in the text
  local label="$1" text="$2" tok; shift 2
  for tok in "$@"; do printf '%s' "$text" | grep -qF -- "$tok" && ok "$label: '$tok'" || fail "$label lacks '$tok'"; done
}
# -- final review, the gate (I1: the agent file shows the grep form the gate allows, -- right after the
# tree-ish) and the fact checker's description (M5)
rdpin "fact-checker.md (I1)" "$FCT" 'git -C <path> grep <pattern> origin/<branch> --' 'git -C <path> grep -n <identifier> origin/<branch> --' 'after `--`'
grep -F '`review-bash-gate.sh`' "$HM" | grep -qF 'origin/<branch> --' && ok "harness-maintenance.md Hooks row: the related grep form ends in -- (I1)" || fail "harness-maintenance.md Hooks row: the related grep form lacks -- (I1)"
grep -qF 'origin/<branch> -- [<paths>]' "$RGATE" && ok "review-bash-gate.sh: header and deny text show -- after the tree-ish (I1)" || fail "review-bash-gate.sh never shows -- after the tree-ish (I1)"
sed -n 's/^description: //p' "$FCA" | grep -qF 'Returns RAN / SKIPPED / BLOCKED.' && ok "fact-checker.md description: RAN / SKIPPED / BLOCKED (M5)" || fail "fact-checker.md description does not name BLOCKED (M5)"
# -- final review, readiness contracts (C1, I2 to I6, M1 to M5, M8, row order)
# C1: a finished case file whose base is not the resolved base would hide the code between the two bases
rdpin "readiness.md step 3 (C1, another base)" "$RDA3" 'whose `base:` is not the resolved base' 'compared as shas, never as ref names' 'is skipped like an unfinished one' \
  'its path and its `base:`' 'the newest finished one with the same base' 'every changed code file counts as unreviewed'
# 2026-12-17 (a second rolled-out project): case files written before `branch:` existed were never found, so every
# code file was reported unreviewed; a resumed one held an earlier `## Final` above later rounds
rdpin "readiness.md step 3 (2026-12-17, no branch:)" "$RDA3" 'A case file with no `branch:`' 'its `base:` resolves to the resolved base' \
  'the branch was assumed (the case file predates `branch:`)' 'its last `## ` heading starts `## Final`' 'its newest round folder' \
  'the highest number `N`' 'it over-reports' 'the `evidence` names round `N`' 'A case file with `branch:` keeps the rules above'
# fix round 1: only when no finished case file of this branch and base exists (two branches cut from one base, both
# reviewed before the update, would otherwise both qualify); the evidence names the file; branch: null is a detached review
rdpin "readiness.md step 3 (2026-12-17, fix round 1)" "$RDA3" 'with no `branch:` key' 'only when no finished case file names `branch: <branch>` with the same base' \
  'the `evidence` names that case file' '`branch: null` is not one' 'a review of a detached head' 'never matches a named branch'
printf '%s' "$RDGR" | grep -qF 'No `branch:` (older): agent step 3.' && ok "guides/readiness.md § The reviewed tree points at the agent's step 3 for a case file with no branch:" || fail "guides/readiness.md § The reviewed tree has no pointer for a case file with no branch:"
rdpin "readiness.md step 5 (C1)" "$RDA5" 'tree-delta.sh <resolved base> <snapshot>'
printf '%s' "$RDGR" | grep -qF 'and the same `base:`' && ok "guides/readiness.md § The reviewed tree: the case file has the same base (C1)" || fail "guides/readiness.md § The reviewed tree does not require the same base (C1)"
# the reproduction: base B0, then c1 (src/a.ts) and c2 (src/b.ts), the review's snapshot taken against c1. Its own
# base lists nothing; with the rule (that case file skipped: the resolved base, no snapshot) src/a.ts is listed
C1X=$(mktemp -d); C1R="$C1X/repo"; mkdir -p "$C1R/src"; C1G() { git -C "$C1R" -c user.email=hc@local -c user.name=harness-check "$@"; }
C1G init -q; printf 'z\n' > "$C1R/src/z.ts"; C1G add -A; C1G commit -qm B0; C1B0=$(C1G rev-parse HEAD)
printf 'a\n' > "$C1R/src/a.ts"; C1G add -A; C1G commit -qm c1; C1C1=$(C1G rev-parse HEAD)
printf 'b\n' > "$C1R/src/b.ts"; C1G add -A; C1G commit -qm c2
tdsnap "$C1R" "$C1C1" "$C1X/r1"
C1O=$(cd "$C1R" && bash "$TD" "$C1C1" "$C1X/r1" 2>/dev/null)
{ [ -f "$C1X/r1/files/src/b.ts.patch" ] && [ -z "$C1O" ] && git -C "$C1R" diff --name-only "$C1B0" | grep -qx src/a.ts; } \
  && ok "C1 reproduction: against the case file's own base (c1) tree-delta lists nothing, though src/a.ts is in the diff against B0" || fail "C1 reproduction did not reproduce: snapshot $([ -d "$C1X/r1/files" ] && echo taken || echo missing), tree-delta '$(printf '%s' "$C1O" | paste -sd';')'"
C1O=$(cd "$C1R" && bash "$TD" "$C1B0" "$C1X/no-review" 2>/dev/null)
{ [ "$(printf '%s\n' "$C1O" | head -1)" = '# no snapshot' ] && printf '%s\n' "$C1O" | grep -qxF "$(printf 'code\tsrc/a.ts')"; } \
  && ok "C1 with the rule: that case file skipped, tree-delta <B0> with no snapshot lists src/a.ts" || fail "C1 with the rule: tree-delta <B0> <no snapshot> gave '$(printf '%s' "$C1O" | paste -sd';')'"
rm -rf "$C1X" "$TDI"
# I2: without since, a re-check's prover is a first check over the whole diff: no focus narrows it
rdpin "readiness.md step 4 (I2)" "$RDA4" 'neither `focus:` nor `focus_tests:` without `since:`'
rdpin "test-prover.md § The brief (I2)" "$TPB" '`focus` and `focus_tests` are read only together with `since`'
rdpin "guides/readiness.md § Re-check (I2)" "$RDGC" 'both only with `since`'
# I3: hunks left without a mutant are named, and counted in the note
rdpin "test-prover.md (I3)" "$TPP" 'each behaviour hunk left without a mutant' 'limit reached' 'every mutant `not_run`'
rdpin "test-prover.md § Output (I3)" "$TPO" 'coverage: {hunks_mutated: <X>, hunks: <Y>, not_run: <N>'
rdpin "readiness.md step 8 (I3)" "$RDA8" '"hunks mutated X of Y"' 'the `not_run` count' 'whenever X < Y or N > 0'
# I4: a suite that fails in a clean copy blocks readiness; the prover check stays skipped with its reason
rdpin "readiness.md step 6 (I4)" "$RDA6" '`baseline tests fail`' 'status `BLOCKED`' 'block_reason: "baseline tests fail: <the last line of its tail>"' 'the other checks still run and are recorded'
rdpin "guides/readiness.md § Status block (I4)" "$RDGS" 'other than `baseline tests fail`' 'silent, `baseline tests fail`,'
rdpin "test-prover.md (I4)" "$TPP" 'timed out at 540 s' 'baseline: {exit, seconds, tail}'
if [ "$H" = "$ROOT/core" ]; then
  RDD2=$(rdsec '^### 2\. ' '^### 3\. ' "$ROOT/docs/2026-12-10-readiness-design.md")
  rdpin "readiness design § 2 (I4)" "$RDD2" 'the readiness status is `BLOCKED`' 'amended in review'
fi
# I5: three ways a fixed finding stayed open
rdpin "readiness.md § Re-check (I5)" "$RDAR" 'a fixed `F` id'"'"'s file' 'that file in `focus`' '`killed` or `gone`' 'no `rechecked` entry' 'stays `open`'
rdpin "readiness.md step 4 (I5)" "$RDA4" 'each fixed `F` id'"'"'s file that is in `changed_files`'
rdpin "test-prover.md § The brief (I5)" "$TPB" '`result: gone`'
rdpin "test-prover.md § Output (I5)" "$TPO" 'killed | survived | not_run | gone'
rdpin "guides/readiness.md § Re-check (I5)" "$RDGC" 'a fixed `F` id'"'"'s file' '`gone`'
# I6: an Agent tool without run_in_background returns a launched message; that is not the child's reply
rdpin "readiness.md step 4 (I6)" "$RDA4" 'run_in_background: false' 'when the tool takes it' 'that is not a reply' 'one line saying which child you are waiting for' \
  'write neither the status block nor the readiness file' 'do not read the child'"'"'s output file' 'continue when its reply arrives'
rdpin "readiness.md Fix (I6)" "$RDAF" 'run_in_background: false' 'when the tool takes it' 'step 4'"'"'s no-flag case'
rdpin "readiness.md step 6 (I6)" "$RDA6" 'step 4'"'"'s no-flag case'
# M1, M2, M4: the prover's diff leaves .claude/ out; busy is not a result; --hunks that fails gives no hunks
rdpin "test-prover.md (M1, M2, M4)" "$TPT" 'review-tree.sh --tree <worktree> diff --cached <base>' '`error: busy` is not a result: send that call again, alone.' \
  'a non-zero exit means no hunks for that file'
# M3: a re-check widens changed_files by the readiness's own last snapshot
rdpin "readiness.md § Re-check (M3)" "$RDAR" 'tree-delta.sh <resolved base> <its last c<n> snapshot>' 'cannot narrow it'
# M5: shape gaps
rdpin "readiness.md step 6 (M5)" "$RDA6" 'result: null'
rdpin "readiness.md step 1 (M5)" "$RDA1" 'default from that file'"'"'s block'
rdpin "readiness.md § Re-check (M5)" "$RDAR" 'keeps its id'
if [ "$H" = "$ROOT/core" ]; then
  sed -n '/^## Acceptance/,$p' "$ROOT/docs/2026-12-10-readiness-design.md" | tr '\n' ' ' | sed 's/  */ /g' | grep -qF '60-minute lease' && ok "readiness design Acceptance 4 names the 60-minute lease (M8, wave 4)" || fail "readiness design Acceptance 4 lacks the 60-minute lease qualifier (M8, wave 4)"
fi
printf '%s\n' "$(grep -F '| [readiness.md](./guides/readiness.md) |' "$H/CLAUDE.md")" | trim_cell 3 | grep -qF 'fact-checker (injected at dispatch), `/readiness`' \
  && ok "CLAUDE.md guides table: (injected at dispatch) follows the three agents, /readiness after it" || fail "CLAUDE.md guides table: the injected note reads as if /readiness were injected"
# -- final review, flow (M5: which phase's agent count the readiness step uses in /fix-bug)
for f in "$H/commands/fix-bug.md" "$WF" "$TH"; do
  tr '\n' ' ' < "$f" | sed 's/  */ /g' | grep -qF 'the readiness step counts on the gate'"'"'s phase' && ok "$(basename "$f"): the readiness step counts on the gate's phase (M5)" || fail "$(basename "$f") never says which phase's count the readiness step uses (M5)"
done
# -- final review, prover script and template (M10)
if [ "$H" = "$ROOT/core" ]; then
  tr '\n' ' ' < "$ROOT/project-template/project.md" | sed 's/  */ /g' | grep -qF 'MSBuild node reuse' && ok "project template: a .NET recipe turns off MSBuild node reuse (M10)" || fail "project template never mentions MSBuild node reuse (M10)"
fi
# -- wave 2, prover (acceptance replays, 2026-12-14: 1 of 8 review points caught): the rulings, each where it lives
TPA="$AG/test-prover.md"; TPT=$(tr '\n' ' ' 2>/dev/null < "$TPA" | sed 's/  */ /g')
TP3=$(rdsec '^3\. \*\*Baseline' '^4\. ' "$TPA"); TP5=$(rdsec '^5\. \*\*Mutants' '^6\. ' "$TPA"); TP6=$(rdsec '^6\. \*\*Tests that never fail' '^7\. ' "$TPA")
TPF=$(rdsec '^## Findings' '^## Output' "$TPA"); TPO=$(sed -n '/^## Output/,$p' "$TPA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
TPB=$(rdsec '^## The brief' '^## Before anything runs' "$TPA"); TPP=$(rdsec '^## Procedure' '^1\. \*\*Open' "$TPA")
# A1, A2, A3: two more kinds, their order and budget; the severity of their survivors
rdpin "test-prover.md step 5 (A1 conditional)" "$TP5" '`conditional`' 'a boolean, flag, parameter or emptiness test' 'the `revert` first'
# fix round 1 (I1): one case dropped, never the base's value there, a condition real inputs can make false, one narrowing retry, distinct lines first
rdpin "test-prover.md step 5 (I1 conditional)" "$TP5" 'drops exactly one case' 'the narrowest case' 'never the base'"'"'s value' 'false for some real input' \
  'name that input in `what`' 'counts against `per_hunk`' 'distinct value-producing lines'
printf '%s' "$TP5" | grep -qF 'is its own emptiness test' && fail "test-prover.md: an emptiness test still qualifies every value (I1, M9)" || ok "test-prover.md: no value is its own emptiness test (I1, M9)"
rdpin "test-prover.md step 5 (I1 call-site)" "$TP5" 'only when it differs from the default' 'one option, not the whole object' 'more than 5 call sites'
# fix round 1 (M2, M3, M8, R1, R2): re-check scope, call-site severity, calibration edges, a 60 s floor, test_one for every try
rdpin "test-prover.md (M2)" "$TPT" 'fresh hunk mutants' 'not limited by `focus`'
rdpin "test-prover.md § Findings (M3)" "$TPF" 'the only caller that selects the changed behaviour'
rdpin "test-prover.md step 5 (M8, R1, R2)" "$TP5" 'a calibration that times out sets it to 540' 'fails is `BLOCKED` with its `tail`' '3 × the calibration'"'"'s seconds, at least 60' \
  'only when no test file can be related'
# fix round 1 (I2): a never-fails finding needs the three facts; the rest is one count; at most 5
rdpin "test-prover.md step 6 (I2)" "$TP6" '(a)' '(b)' '(c)' 'names the input or setup line' '"not assessed: N tests"' 'At most 5 `never-fails` findings per run' 'the three facts in `evidence`'
# fix round 2: the re-check tries the evidence mutant; fact (c) needs a value the mutant changes; "never" stated; the count
# note counts only new or changed tests no mutant failed; the conditional's ranking and line order; renamed files
TP4=$(rdsec '^4\. \*\*The hunks' '^5\. ' "$TPA")
rdpin "test-prover.md § The brief (fix 2, I1)" "$TPB" 'tries the mutants its `evidence` names'
rdpin "test-prover.md step 6 (fix 2, I2)" "$TP6" 'reaches a value the mutant changes' 'no mutant of this pass failed it' 'that no mutant failed'
rdpin "test-prover.md step 5 (fix 2)" "$TP5" 'never displaces the first conditional of another value line' 'nor the value the new code already gives there' \
  'reaches an output field' 'only for a body this pass'"'"'s hunks changed'
rdpin "test-prover.md step 4 (fix 2, rename)" "$TP4" 'A renamed file'"'"'s changed lines are hunks like any other'
rdpin "guides/readiness.md § Re-check (fix 2, I1)" "$(awk '/^## /{f=($0=="## Re-check");next} f' "$RDG" | tr '\n' ' ' | sed 's/  */ /g')" 'fails under its evidence mutant'
rdpin "readiness.md step 8 (fix 2)" "$(rdsec '^8\. \*\*Report' '^\*\*Re-check' "$AG/readiness.md")" '`not re-assessed this pass:`' 'at 540 s it is `not_run`'
if [ "$H" = "$ROOT/core" ]; then
  tr '\n' ' ' < "$ROOT/project-template/project.md" | grep -qF 'the conditionals' && ok "project template: the conditionals (fix 2)" || fail "project template: singular 'the conditional' (fix 2)"
fi
rdpin "test-prover.md step 5 (A2 call-site)" "$TP5" '`call-site`' 'Grep' 'never under `.claude/`' 'never a test file' 'at most 5 per run' 'the only mutants outside the diff'"'"'s hunks'
rdpin "test-prover.md step 5 (A3 budget)" "$TP5" 'count toward `max_mutants`, not `per_hunk`'
rdpin "test-prover.md § Output (A1, A2)" "$TPO" 'kind: revert | conditional | negate | constant | remove-call | call-site' 'what: <'
rdpin "test-prover.md § Findings (A3)" "$TPF" 'A surviving `conditional` or `call-site` is `minor`' 'a revert in effect'
# A4: never-fails needs a mutant that changed a line the test executes, the test in that mutant's run
printf '%s' "$TP6" | grep -qF 'got a mutant in this pass' && fail "test-prover step 6 still judges a test by its hunk getting a mutant (A4)" || ok "test-prover step 6 no longer judges a test by its hunk (A4)"
# A5: a try's limit is measured against a run that includes one rebuild; timeouts are counted
rdpin "test-prover.md (A5 calibration)" "$TPT" '--touch' 'Calibration'
rdpin "test-prover.md § Output (A5)" "$TPO" 'coverage: {hunks_mutated: <X>, hunks: <Y>, not_run: <N>, timed_out: <T>}'
grep -qF -- '--touch <file>' "$PV" && ok "prover.cjs documents run --touch <file> (A5)" || fail "prover.cjs never documents run --touch (A5)"
# A6: a failing baseline runs once more before the prover gives up
rdpin "test-prover.md step 3 (A6)" "$TP3" 'run it once more' 'fails twice' 'flaky baseline:' 'the failing tests of each run'
# C5 N1: gone only when the mutated code is no longer in the file
rdpin "test-prover.md § The brief (N1)" "$TPB" 'no longer in the file' 'rebuilt against it and tried'
# C6: one try at a time, said where the try is sent
rdpin "test-prover.md step 5 (C6)" "$TP5" 'Send each `try` alone'
printf '%s' "$TPP" | grep -qF 'never several in one message' && fail "test-prover.md still keeps the one-at-a-time rule only above the steps (C6)" || ok "test-prover.md: the one-at-a-time rule moved beside try (C6)"
RDA="$AG/readiness.md"; RDA8=$(rdsec '^8\. \*\*Report' '^\*\*Re-check' "$RDA")
rdpin "readiness.md step 8 (A5, A6, I2)" "$RDA8" 'the `timed_out` count whenever it is above 0' 'flaky baseline:' '`not assessed:`'
if [ "$H" = "$ROOT/core" ]; then
  PTT=$(tr '\n' ' ' < "$ROOT/project-template/project.md" | sed 's/  */ /g')
  rdpin "project template (A3, A5, A6, M6)" "$PTT" 'call-site mutants count toward it' 'a plain test command works' 'MSBuild node reuse' 'a symlinked dependency folder'
  printf '%s' "$PTT" | grep -qF 'build first, then test with no build' && fail "project template still asks a compiled stack to build first (M6)" || ok "project template: no build-first advice (M6)"
  # 2026-12-17 (a second rolled-out project): a symlinked dependency folder broke a build plugin that resolves its
  # own dependencies by real path, and the runner wrote its cache into the main tree; a hard-linked copy worked
  rdpin "project template, prover setup (2026-12-17)" "$PTT" 'cp -al ../../../node_modules node_modules && rm -rf node_modules/.vite node_modules/.cache' \
    'the caches your runner keeps there' 'On another filesystem, or one without hard links, a real install' 'by real path'
  printf '%s' "$PTT" | grep -qF 'ln -s ../../../node_modules' && fail "project template still shows the symlinked dependency folder as the setup example" || ok "project template: the setup example is no longer a symlink"
  RDDT=$(tr '\n' ' ' < "$ROOT/docs/2026-12-10-readiness-design.md" | sed 's/  */ /g')
  rdpin "readiness design (wave 2, prover)" "$RDDT" '`conditional`' '`call-site`' 'run a second time' 'after acceptance, 2026-12-14'
fi
# -- wave 2, facts (B2, N4): the fact checker judges a related repo only at the fetched ref; several branches per path
RDA="$AG/readiness.md"; RDA4=$(rdsec '^4\. \*\*Dispatch' '^5\. ' "$RDA")
rdpin "readiness.md step 4 (B2)" "$RDA4" 'two entries with the same `path`'
FCA="$AG/fact-checker.md"; FCT=$(tr '\n' ' ' 2>/dev/null < "$FCA" | sed 's/  */ /g')
rdpin "fact-checker.md (B2)" "$FCT" 'judged only against `origin/<branch>` as fetched' 'merge-base --is-ancestor X origin/B' 'never `false` or `stale`' '"branch not in related_repos"' 'two entries may share a path'
rdpin "fact-checker.md (M5, R3)" "$FCT" 'judge it at each' 'none dropped' '`unverified` only when the rules give it no ref'
grep -qF 'no backslash after `git -C <path>`' "$RGATE" && ok "review-bash-gate.sh header: no backslash after git -C <path> (N4)" || fail "review-bash-gate.sh header still says no backslash in the command (N4)"
if [ "$H" = "$ROOT/core" ]; then
  RDDT=$(tr '\n' ' ' < "$ROOT/docs/2026-12-10-readiness-design.md" | sed 's/  */ /g')
  rdpin "readiness design (wave 2, facts)" "$RDDT" '`origin/<branch>` as fetched' 'after acceptance, 2026-12-14'
fi
# -- wave 2, shapes and docs (C1 to C5)
RDA="$AG/readiness.md"; RDO=$(sed -n '/^## Output/,$p' "$RDA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
rdpin "readiness.md § Output (C1)" "$RDO" 'no code fence' 'nothing after its closing `---`' 'is not the reply'
rdpin "commands/readiness.md § Report (C1)" "$(sed -n '/^## Report/,$p' "$H/commands/readiness.md" | tr '\n' ' ' | sed 's/  */ /g')" 'unchanged and complete' 'a fence around it is acceptable' 'the readiness-file path is always the last line'
# C2, N3: the flow's recap carries the note verbatim; changed_files absent, not [], means Coder never replied
rdpin "ai-workflow.md step 8 (C2)" "$(rdsec '^8\. \*\*Finish' '^## Bug mode' "$WF")" 'the readiness note verbatim' 'never a summary'
rdpin "ai-workflow.md § Bug mode (C2)" "$(rdsec '^\*\*B7\. Fix' '^## Mechanical' "$WF")" 'readiness note verbatim'
rdpin "ai-workflow.md § Resume (N3)" "$(tr '\n' ' ' < "$WF" | sed 's/  */ /g')" '`changed_files` absent (not `[]`'
# C3: the lead copies the scratchpad from its environment; a hunter denied there says so
ARG="$H/guides/adversarial-review.md"
rdpin "adversarial-review.md § Hunt capsule (C3)" "$(rdsec '^### Hunt capsule' '^### Hunt reply' "$ARG")" 'copied verbatim from your own environment' 'never built' 'scratchpad: none'
rdpin "commands/adversarial-review.md (C3)" "$(tr '\n' ' ' < "$H/commands/adversarial-review.md" | sed 's/  */ /g')" 'copied verbatim' '/scratchpad/'
rdpin "adversarial-reviewer.md (C3, M4)" "$(tr '\n' ' ' < "$AG/adversarial-reviewer.md" | sed 's/  */ /g')" 'scratchpad denied:' 'states the consequence and the fix'
# C5 Task 1 clause: a promoted entry agreed at once takes consequence and suggestion from the promoter's ruling
rdpin "adversarial-review.md (M4)" "$(rdsec '^A `PROMOTE` makes the entry' '^Its `N−1` rulings' "$ARG")" 'also states the consequence and the fix' 'copies them'
tr '\n' ' ' < "$ARG" | sed 's/  */ /g' | grep -qF 'from the promoter'"'"'s ruling, never a placeholder' && ok "adversarial-review.md: a promoted entry agreed at once gets consequence and suggestion from the promoter (Task 1 clause)" || fail "adversarial-review.md: a promoted entry agreed at once keeps placeholder fields (Task 1 clause)"
# C4: acceptEdits cannot run the flows on the measured version
tr '\n' ' ' < "$HM" | grep -qF 'acceptEdits' && ok "harness-maintenance.md names the acceptEdits limit (C4)" || fail "harness-maintenance.md never says acceptEdits cannot run the team flow (C4)"
if [ "$H" = "$ROOT/core" ]; then
  tr '\n' ' ' < "$ROOT/README.md" | grep -qF 'acceptEdits' && ok "README.md names the acceptEdits limit (C4)" || fail "README.md never says acceptEdits cannot run the team flow (C4)"
fi
# -- wave 3 (owner, 2026-12-15): assertion mutants, the one kind that edits a test file (one the diff added or
# changed). Form (a): a test that killed a code mutant, run again with the assertion that failed deleted; form (b):
# a test no mutant failed, its main assertion inverted. At most 5 per run, after every code mutant, minor findings.
TPA="$AG/test-prover.md"; TPT=$(tr '\n' ' ' 2>/dev/null < "$TPA" | sed 's/  */ /g')
TP5=$(rdsec '^5\. \*\*Mutants' '^6\. ' "$TPA"); TP6=$(rdsec '^6\. \*\*Tests that never fail' '^7\. ' "$TPA")
TPF=$(rdsec '^## Findings' '^## Output' "$TPA"); TPO=$(sed -n '/^## Output/,$p' "$TPA" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')
TPB=$(rdsec '^## The brief' '^## Before anything runs' "$TPA")
TPAB=$(wc -c < "$TPA" 2>/dev/null || echo 0); TPAB=${TPAB// /}
[ "$TPAB" -le 18200 ] && ok "agents/test-prover.md is $TPAB bytes, within its 18,200 ceiling (wave 4)" || fail "agents/test-prover.md is $TPAB bytes, over its 18,200 ceiling (wave 4)"
sed -n 's/^description: //p' "$TPA" | grep -qF 'assertions' && ok "test-prover description names its assertion tries (wave 3)" || fail "test-prover description never names assertions (wave 3)"
rdpin "test-prover.md step 5 (wave 3)" "$TP5" '`assertion`: the only kind that edits a test file' 'never a test file'
rdpin "test-prover.md step 6 (wave 3)" "$TP6" '**Assertion tries**' 'after every code mutant' 'form (a) before (b)' 'toward `max_mutants`, not `per_hunk`' \
  'names or assertions refer to the changed behaviour' 'one test case' 'more than one assertion' 'the assertion that failed' '`diff -u` of the test file' \
  'no finding and no note' 'out of the "not assessed" count' 'not among the 5 `never-fails`'
rdpin "test-prover.md § The brief (wave 3)" "$TPB" 'An `assertion` entry' 'as it now stands' 'the code mutant alone'
# -- wave 3 fix round 1: a finding only for an assertion of the outcome the mutant changes (I1); each try's result is
# its own test's (I2); minors 1-6; the max_assertions limit (B); the conditional's selection step (C)
rdpin "test-prover.md step 6 (wave 3 fix 1)" "$TP6" 'at most `max_assertions` per run' 'claims the outcome the mutant changes, not another input' \
  'runs that test alone' 'its result is that test'"'"'s' 'only others fail: `survived`' 'on a re-check too' 'no room left: say so in `notes`' \
  '(a `revert` first)' 'not one that qualifies as `never-fails`' 'a `try` on unmutated code that inverts its main assertion' \
  'It fails at that line' 'any other failure: `not_run`' 'never also a `never-fails` finding'
printf '%s' "$TP6" | grep -qF 'reads as a check of the mutated behaviour' && fail "test-prover step 6 still finds on any assertion that reads as a check of the behaviour (wave 3 fix 1, I1)" || ok "test-prover step 6: a finding needs an assertion of the outcome the mutant changes (wave 3 fix 1, I1)"
rdpin "test-prover.md § The brief (wave 3 fix 1)" "$TPB" '{id, mutant, kind: assertion, form}' '`gone` if that test kills it'
rdpin "test-prover.md limits (wave 3 fix 1, B)" "$(rdsec '^4\. \*\*Limits' '^A skip opens' "$TPA")" '`readiness.max_assertions` (default 5; 0: none)'
rdpin "test-prover.md step 5 (wave 3 fix 1, C)" "$(rdsec '^5\. \*\*Mutants' '^6\. ' "$TPA")" 'its selection step' 'one line per case' 'Grep the tests' \
  'Never drop the main case' 'that is the `revert`' 'not inside a helper'
rdsec '^5\. \*\*Mutants' '^6\. ' "$TPA" | grep -qF 'a case it did not mean to drop' && fail "test-prover step 5 still retries a conditional only when killed by a case it did not mean to drop (wave 3 fix 1, C)" || ok "test-prover step 5: the old conditional retry condition is gone (wave 3 fix 1, C)"
# -- wave 3 fix round 2: the cases come from what is in scope, not only what the line names; a filter that runs no
# test is not a pass; the collection shape is back; the design names the selection step and max_assertions
TP5F2=$(rdsec '^5\. \*\*Mutants' '^6\. ' "$TPA")
rdpin "test-prover.md step 5 (wave 3 fix 2)" "$TP5F2" 'the flags, parameters and conditions in scope give this line' 'the entries without those whose value is empty'
printf '%s' "$TP5F2" | grep -qF 'the line distinguishes' && fail "test-prover step 5 still takes the cases from what the line itself distinguishes (wave 3 fix 2)" || ok "test-prover step 5: the cases come from the flags, parameters and conditions in scope (wave 3 fix 2)"
rdsec '^6\. \*\*Tests that never fail' '^7\. ' "$TPA" | grep -qF '(a filter that runs no test: `not_run`)' && fail "test-prover step 6 still states the no-test rule for assertion tries only (wave 4: it is step 5's, for every try)" || ok "test-prover step 6: the no-test rule is step 5's, said once (wave 4)"
if [ "$H" = "$ROOT/core" ]; then
  rdpin "readiness design (wave 3 fix 2)" "$(tr '\n' ' ' < "$ROOT/docs/2026-12-10-readiness-design.md" | sed 's/  */ /g')" \
    'Amended 2026-12-15: a selection step' '`readiness.max_assertions` (default 5; 0 turns assertion mutants off)' 'claims the outcome the mutant changes'
fi
# -- wave 3 fix round 3 (replay, round 5): covered means a test expects a non-empty value from this line; the
# selection step orders the choice and never suppresses a conditional on a line with a second case
TP5F3=$(rdsec '^5\. \*\*Mutants' '^6\. ' "$TPA")
rdpin "test-prover.md step 5 (wave 3 fix 3)" "$TP5F3" 'expects a non-null, non-empty value from this line' 'does not cover it' \
  'the try judges, not the reading' 'no second case' 'retry once on another uncovered case' 'you name that input in `what`' '(a collection or record)'
for neg in 'Every case asserted' 'a value the drop would change'; do
  printf '%s' "$TP5F3" | grep -qF "$neg" && fail "test-prover step 5 still says '$neg' (wave 3 fix 3)" || ok "test-prover step 5 no longer says '$neg' (wave 3 fix 3)"
done
if [ "$H" = "$ROOT/core" ]; then
  rdpin "readiness design (wave 3 fix 3)" "$(tr '\n' ' ' < "$ROOT/docs/2026-12-10-readiness-design.md" | sed 's/  */ /g')" \
    'a non-empty value expected' 'never skips a line that has a second case'
fi
rdpin "guides/readiness.md § Re-check (wave 3 fix 1)" "$(awk '/^## /{f=($0=="## Re-check");next} f' "$RDG" | tr '\n' ' ' | sed 's/  */ /g')" '`assertion` one: with its form'
rdpin "test-prover.md § Findings (wave 3)" "$TPF" 'an `assertion` finding are `minor`' 'the cited assertion' 'deleted or inverted assertion'
rdpin "test-prover.md § Output (wave 3)" "$TPO" '| call-site | assertion'
rdpin "guides/readiness.md § Re-check (wave 3)" "$(awk '/^## /{f=($0=="## Re-check");next} f' "$RDG" | tr '\n' ' ' | sed 's/  */ /g')" 'an `assertion` one'
rdpin "readiness.md step 8 (wave 3)" "$(rdsec '^8\. \*\*Report' '^\*\*Re-check' "$AG/readiness.md")" 'the `assertion` tries'
rdpin "readiness.md § Re-check (wave 3)" "$(rdsec '^\*\*Re-check\.\*\*' '^\*\*Fix\*\*' "$AG/readiness.md")" 'an `assertion` finding'
rdpin "coder.md § Input (wave 3)" "$(tr '\n' ' ' < "$AG/coder.md" | sed 's/  */ /g')" 'An `assertion` finding is fixed in that test only'
if [ "$H" = "$ROOT/core" ]; then
  rdpin "project template (wave 3)" "$(tr '\n' ' ' < "$ROOT/project-template/project.md" | sed 's/  */ /g')" 'so do assertion tries' \
    '"per_hunk": 3, "max_assertions": 5}' '0 turns the kind off'
  rdpin "readiness design (wave 3)" "$(tr '\n' ' ' < "$ROOT/docs/2026-12-10-readiness-design.md" | sed 's/  */ /g')" 'Amended 2026-12-15: assertion mutants'
fi
# -- wave 4 (2026-12-16, first rolled-out project), item 1: the default diff base. One home, reviewer.md § Procedure
# step 1; its chain, read from the text and executed: a repo whose only default branch is `main` resolves, and
# `origin/stable` wins when it exists. The commands point at that step and state no chain of their own.
RVS=$(rdsec '^1\. \*\*Resolve the diff base' '^2\. \*\*Read the spec' "$AG/reviewer.md")
BCREFS=$(printf '%s' "$RVS" | sed -n 's/.*Else the first of \(.*\) that `git rev-parse.*/\1/p' | grep -o '`[^`]*`' | tr -d '`' | paste -sd' ')
BCVER=$(printf '%s' "$RVS" | grep -o '`git rev-parse --verify[^`]*<ref>`' | head -1 | tr -d '`')
BCMB=$(printf '%s' "$RVS" | grep -o '`BASE=\$(git merge-base HEAD <ref>)`' | head -1 | tr -d '`')
[ "$BCREFS" = "origin/stable origin/master origin/main master main" ] && ok "reviewer.md step 1: the default chain is origin/stable, origin/master, origin/main, master, main" \
  || fail "reviewer.md step 1: the default chain reads '$BCREFS', want 'origin/stable origin/master origin/main master main'"
bcres() { # bcres <repo>: "<ref> <base sha>" by the chain as reviewer.md states it, or "none"
  ( cd "$1" && for r in $BCREFS; do if eval "${BCVER//<ref>/$r}" >/dev/null 2>&1; then eval "${BCMB//<ref>/$r}"; printf '%s %s' "$r" "$BASE"; exit 0; fi; done; printf none )
}
BCX=$(mktemp -d); BCA="$BCX/a"; BCB="$BCX/b"
git init -q -b main "$BCA"; git -C "$BCA" config user.email hc@local; git -C "$BCA" config user.name harness-check
for c in c1 c2; do git -C "$BCA" commit -q --allow-empty -m "$c"; done; BC1=$(git -C "$BCA" rev-parse HEAD~1); BC2=$(git -C "$BCA" rev-parse HEAD)
git -C "$BCA" switch -q -c feature; git -C "$BCA" commit -q --allow-empty -m c3
if [ -n "$BCVER" ] && [ -n "$BCMB" ]; then
  [ "$(bcres "$BCA")" = "main $BC2" ] && ok "default base: a repo whose only default branch is main resolves to the merge-base with main" || fail "default base, only main: '$(bcres "$BCA")', want 'main $BC2'"
  git -C "$BCA" update-ref refs/remotes/origin/stable "$BC1"
  [ "$(bcres "$BCA")" = "origin/stable $BC1" ] && ok "default base: origin/stable is preferred when it exists" || fail "default base with origin/stable: '$(bcres "$BCA")', want 'origin/stable $BC1'"
  git -C "$BCA" update-ref -d refs/remotes/origin/stable; git -C "$BCA" update-ref refs/heads/master "$BC1"; git -C "$BCA" update-ref refs/remotes/origin/main "$BC2"
  [ "$(bcres "$BCA")" = "origin/main $BC2" ] && ok "default base: origin/main comes before a local master" || fail "default base, origin/main and master: '$(bcres "$BCA")', want 'origin/main $BC2'"
  git init -q -b trunk "$BCB"; git -C "$BCB" -c user.email=hc@local -c user.name=hc commit -q --allow-empty -m t1
  [ "$(bcres "$BCB")" = none ] && ok "default base: no ref of the chain → none" || fail "default base, only trunk: '$(bcres "$BCB")', want none"
else fail "reviewer.md step 1: no literal \`git rev-parse --verify … <ref>\` or \`BASE=\$(git merge-base HEAD <ref>)\` to execute"; fi
rm -rf "$BCX"
rdpin "reviewer.md step 1 (wave 4)" "$RVS" 'Explicit `--base=<ref>` → use it' 'pass `--base=<ref>`'
for f in commands/adversarial-review.md commands/readiness.md commands/reviewer.md; do
  BCT=$(tr '\n' ' ' < "$H/$f" | sed 's/  */ /g')
  { printf '%s' "$BCT" | grep -qF '§ Procedure step 1' && ! printf '%s' "$BCT" | grep -qE 'origin/(stable|master|main)|falling back to master'; } \
    && ok "$f: the default base points at reviewer.md § Procedure step 1 and states no chain of its own" || fail "$f: the default base does not point at reviewer.md § Procedure step 1, or restates a chain"
done
# item 2: the delta finding's id is R<n>; D<n> stays the lead's decisions (team-contract.md § Message shapes)
W4G=$(tr '\n' ' ' < "$RDG" | sed 's/  */ /g'); W4RA=$(tr '\n' ' ' < "$AG/readiness.md" | sed 's/  */ /g')
for t in '`D<n>`' 'id: D1' 'A `D` id'; do printf '%s' "$W4G" | grep -qF -- "$t" && fail "guides/readiness.md still names the delta finding '$t' (wave 4: R<n>)" || ok "guides/readiness.md: no delta id '$t' (wave 4)"; done
rdpin "guides/readiness.md (wave 4, R<n>)" "$W4G" '`R<n>` (`delta`)' 'One `R<n>` lists every `code` line' 'id: R1, check: delta' 'An `R` id is `fixed`'
for t in '`D<n>`' 'open `D` keeps'; do printf '%s' "$W4RA" | grep -qF -- "$t" && fail "agents/readiness.md still names the delta finding '$t' (wave 4)" || ok "agents/readiness.md: no delta id '$t' (wave 4)"; done
rdpin "agents/readiness.md (wave 4, R<n>)" "$W4RA" 'one finding `R<n>`' 'An open `R` keeps its id'
rdpin "ai-workflow.md § Resume (wave 4, R<n>)" "$RSM" 'A non-`R` id in `fixed`'
printf '%s' "$RSM" | grep -qF 'non-`D` id' && fail "ai-workflow.md § Resume still says a non-D id" || ok "ai-workflow.md § Resume: no non-D id (wave 4)"
grep -qF 'decisions `D<n>` by the lead' "$TC" && ok "team-contract.md: the lead's decisions keep D<n>" || fail "team-contract.md: the lead's decisions lost D<n>"
if [ "$H" = "$ROOT/core" ]; then
  rdpin "readiness design (wave 4)" "$(tr '\n' ' ' < "$ROOT/docs/2026-12-10-readiness-design.md" | sed 's/  */ /g')" 'Amended 2026-12-16' 'collided with the lead'"'"'s decisions `D<n>`' '`R<n>`'
fi
# items 3 and 7, the script: a 60-minute lease; run, try and close each beat
grep -qF 'LEASE_MS = 60 * 60 * 1000' "$PV" && ok "prover.cjs: the lease is 60 minutes (wave 4)" || fail "prover.cjs: LEASE_MS is not 60 * 60 * 1000 (wave 4)"
for fn in run tryMutant close; do
  awk -v f="$fn" '$0 ~ "^(async )?function "f"\\(" {p=1} p && /^}/ {exit} p' "$PV" | grep -qF 'beat(wt)' && ok "prover.cjs $fn beats (wave 4)" || fail "prover.cjs $fn never beats (wave 4)"
done
# items 4-7 in the agent: a try that ran no test, a cached calibration, the git dir, the lock before each try
TPW4=$(rdsec '^5\. \*\*Mutants' '^6\. ' "$TPA")
rdpin "test-prover.md step 5 (wave 4)" "$TPW4" 'shows no test ran' 'no test files found' 'whatever its exit' 'or its tail shows no test ran' \
  'replayed from a cache' 'check the measurement lock again' '`measurement lock`'
rdpin "test-prover.md (wave 4, git dir)" "$(tr '\n' ' ' < "$TPA" | sed 's/  */ /g')" '`git_dir_changed: true`' 'in `notes`' \
  '`block_reason: "setup changed the owner'"'"'s git dir: <git_dir_changes>"`' '`git dir changed: <git_dir_changes>`'
if [ "$H" = "$ROOT/core" ]; then
  rdpin "project template, prover (wave 4)" "$(tr '\n' ' ' < "$ROOT/project-template/project.md" | sed 's/  */ /g')" 'content-hash cache' 'force the run' \
    'install scripts' 'git-hooks manager' 'hooks folder of the main repo' '`CI=1`' 'Ignored build outputs' 'rebuild'
fi
# item 8: the research lead acts on role_context: missing
rdpin "research-workflow.md routing (wave 4)" "$(tr '\n' ' ' < "$H/guides/research-workflow.md" | sed 's/  */ /g')" '`role_context: missing`' 're-dispatch once' '`version_match: unknown`'
# items 9-12 and the nits
grep -qF 'Without a roster' "$TC" && fail "team-contract.md still says 'Without a roster' (wave 4)" || ok "team-contract.md: the no-team case is keyed on the roles in the brief (wave 4)"
grep -qF 'a capsule carrying `roster:`' "$AG/planner.md" && fail "planner.md: standby detection still needs a roster the lead never sends (wave 4)" || ok "planner.md: standby detection needs no roster (wave 4)"
grep -qF 'readiness_file`' "$WF" && ! grep -qF 'file: <readiness_file>' "$WF" && ok "ai-workflow.md: the readiness file is readiness_file in the state block and in § Resume (wave 4)" || fail "ai-workflow.md: the state block and § Resume name the readiness file differently (wave 4)"
W4ME=$(sed -n '/^## Mechanical enforcement/,/^## Tool boundaries/p' "$WF" | tr '\n' ' ' | sed 's/  */ /g')
{ printf '%s' "$W4ME" | grep -qF 'harness-maintenance.md' && printf '%s' "$W4ME" | grep -qF '§ Hooks' && ! printf '%s' "$W4ME" | grep -qF 'two hooks'; } \
  && ok "ai-workflow.md § Mechanical enforcement points at harness-maintenance.md § Hooks (wave 4)" || fail "ai-workflow.md § Mechanical enforcement still lists two hooks or no pointer (wave 4)"
grep -F '| Coder ' "$TC" | grep -qF '`not_applicable[]`' && ok "team-contract.md: Coder's payload row has not_applicable[] (wave 4)" || fail "team-contract.md: Coder's payload row lacks not_applicable[] (wave 4)"
grep -E '^iteration: ' "$TC" | grep -qF 'gate_iter' && ok "team-contract.md: the iteration comment covers gate_iter and the readiness round (wave 4)" || fail "team-contract.md: the iteration comment names test_iter or review_iter only (wave 4)"
for a in coder tester reviewer; do
  grep -E '^iteration: ' "$AG/$a.md" | grep -qF 'default 0' && ok "$a.md: iteration defaults to 0, as ai-workflow.md starts the counters (wave 4)" || fail "$a.md: iteration does not default to 0 (wave 4)"
done
grep -qF 'then resumes the asker' "$TC" && ok "team-contract.md: 'then resumes the asker' (wave 4 nit)" || fail "team-contract.md: 'then resume the asker' (wave 4 nit)"
grep -qF 'Every peer block may also carry' "$TC" && fail "team-contract.md still says the optional fields twice (wave 4 nit)" || ok "team-contract.md: the optional fields are said once (wave 4 nit)"
RDBR=$(sed -n '/^## The brief/,/^## The checks/p' "$RDG")
{ printf '%s\n' "$RDBR" | grep -qE '^fixed: \[' && printf '%s\n' "$RDBR" | grep -qE '^changed_files: \['; } \
  && ok "guides/readiness.md § The brief: fixed: and changed_files: are fields (wave 4 nit)" || fail "guides/readiness.md § The brief: fixed: and changed_files: only in a comment (wave 4 nit)"
# -- wave 4 fix round 1. I1: a lock found mid-run keeps what the prover found so far, and readiness takes its findings
TPW4F=$(tr '\n' ' ' < "$TPA" | sed 's/  */ /g'); RDW4F=$(tr '\n' ' ' < "$AG/readiness.md" | sed 's/  */ /g')
rdpin "test-prover.md (fix round 1, I1)" "$TPW4F" 'with the `mutants`, `findings` and `coverage` gathered so far'
printf '%s' "$TPW4F" | grep -qF 'what ran in `notes`' && fail "test-prover.md: a lock found mid-run still reduces the run to notes (fix round 1, I1)" || ok "test-prover.md: a lock found mid-run no longer reduces the run to notes (fix round 1, I1)"
rdpin "readiness.md step 6 (fix round 1, I1)" "$(rdsec '^6\. \*\*Wait' '^7\. ' "$AG/readiness.md")" 'A `SKIPPED` that carries `findings` (a lock found mid-run)' \
  '`prover: skipped (measurement lock)`' 'become yours as for `RAN`'
rdpin "readiness.md step 8 (fix round 1, I1, M4)" "$(rdsec '^8\. \*\*Report' '^\*\*Re-check' "$AG/readiness.md")" 'cut short by the measurement lock' '`git dir changed:`'
# Minor 3: the base equals HEAD (on the default branch itself): say so and name --base
rdpin "reviewer.md step 1 (fix round 1, M3)" "$(rdsec '^1\. \*\*Resolve the diff base' '^2\. \*\*Read the spec' "$AG/reviewer.md")" 'equals `HEAD`' 'name `--base=<ref>`'
rdpin "readiness.md step 2 (fix round 1, M3)" "$(rdsec '^2\. \*\*The change' '^3\. ' "$AG/readiness.md")" 'the base is `HEAD`' 'pass `--base=<ref>`'
# Minor 2: the script's header says what the fingerprint cannot see
rdpin "prover.cjs header (fix round 1, M2)" "$(sed -n '1,/^"use strict"/p' "$PV" | tr '\n' ' ' | sed 's/\/\/ //g; s/  */ /g')" \
  'a core.hooksPath outside the git dir is not watched' 'another session'
# Minor 5: Planner has no counter: 0, as the contract says for none
grep -qx 'iteration: 0' "$AG/planner.md" && ok "planner.md: iteration: 0 (fix round 1, M5)" || fail "planner.md: iteration is not 0 (fix round 1, M5)"

echo "== 5o. Test-suite surface (2026-12-22) =="
# Its own file, so the loop for that work takes seconds: bash scripts/harness-check-surface.sh
. "$H/scripts/harness-check-surface.sh"

echo "== 6. Spec/plan pair naming =="
PAIR_OK=true
for plan in "$H"/specs/*-plan.md; do
  [ -e "$plan" ] || continue
  spec="${plan%-plan.md}-spec.md"
  design="${plan%-plan.md}-design.md"
  if [ ! -f "$spec" ] && [ ! -f "$design" ]; then
    fail "orphan plan without sibling spec/design: $(basename "$plan")"
    PAIR_OK=false
  fi
done
$PAIR_OK && ok "every -plan.md has a sibling -spec.md or -design.md"

echo "== 7. research-discipline readers =="
check "rules/research-discipline.md exists" test -f "$H/rules/research-discipline.md"
for a in research-lead designer incident-investigator repro-driver reviewer research-critic research-judge; do
  check "$a.md references research-discipline.md" grep -q "rules/research-discipline.md" "$AG/$a.md"
done
for a in searcher web-reader writer; do   # injected at dispatch (role-context.json), named without a Read
  check "$a.md names research-discipline.md" grep -q "research-discipline.md" "$AG/$a.md"
done

echo "== 8. findings template core =="
FT="$H/templates/findings-template.md"
check "templates/findings-template.md exists" test -f "$FT"
for h in "Answer" "Assumptions ledger" "Findings" "Not shown / ruled out" "Decisions" "Open" "Next" "Sources & files"; do
  check "core heading '## $h'" grep -qxF "## $h" "$FT"
done
check "frontmatter has status:" grep -q "^status:" "$FT"

echo "== 9. Project checks (.claude/project/checks.sh, 2026-10-19) =="
run_project_checks() { # run_project_checks <script>: a project's own checks; each FAIL line it prints counts
  local out rc n
  out=$(ROOT="$ROOT" H="$H" bash "$1" 2>&1); rc=$?
  [ -n "$out" ] && printf '%s\n' "$out" | sed 's/^/  /'
  n=$(printf '%s\n' "$out" | grep -c '^ *FAIL ')
  FAILS=$((FAILS + n))
  if [ "$rc" -ne 0 ] && [ "$n" -eq 0 ]; then fail "project/checks.sh exited $rc"; fi
}
PCT=$(mktemp -d)
printf 'echo "  PASS  x"; exit 0\n' > "$PCT/ok.sh"
printf 'echo "  FAIL  y"; exit 1\n' > "$PCT/bad.sh"
printf 'exit 3\n' > "$PCT/silent.sh"
pc_delta() { ( FAILS=0; run_project_checks "$1" >/dev/null 2>&1; echo "$FAILS" ); }
[ "$(pc_delta "$PCT/ok.sh")" = 0 ]     && ok "run_project_checks: passing script adds 0 FAILs"      || fail "run_project_checks: passing script"
[ "$(pc_delta "$PCT/bad.sh")" = 1 ]    && ok "run_project_checks: its FAIL line counts"             || fail "run_project_checks: FAIL line not counted"
[ "$(pc_delta "$PCT/silent.sh")" = 1 ] && ok "run_project_checks: silent non-zero exit counts once" || fail "run_project_checks: silent non-zero exit"
rm -rf "$PCT"
if [ -f "$H/project/checks.sh" ]; then run_project_checks "$H/project/checks.sh"
else echo "  SKIP  no project/checks.sh"; fi

echo
if [ "$FAILS" -eq 0 ]; then
  echo "harness-check: ALL GREEN"
  exit 0
else
  echo "harness-check: $FAILS FAILURE(S)"
  exit 1
fi
