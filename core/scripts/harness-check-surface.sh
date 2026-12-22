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

# ---- part 3: generated_paths, test_paths, and review-tree.sh as the one home of the reviewed change ----
SFT=$(mktemp -d); SFT=$(cd "$SFT" && pwd -P); SFR="$SFT/repo"; mkdir -p "$SFT/.claude/scripts" "$SFT/.claude/hooks/lib" "$SFR/.claude"
cp "$H/scripts/review-tree.sh" "$H/scripts/tree-delta.sh" "$SFT/.claude/scripts/" 2>/dev/null
cp "$H/hooks/lib/review-paths.cjs" "$SFT/.claude/hooks/lib/" 2>/dev/null
SFRT="$SFT/.claude/scripts/review-tree.sh"; SFTD="$SFT/.claude/scripts/tree-delta.sh"; SFTAB=$(printf '\t')
sfproject() { printf '# facts\n\n```json harness\n%s\n```\n' "$1" > "$SFT/.claude/project.md"; }   # sfproject <json>: the project.md beside the scripts
sfg() { git -C "$SFR" -c user.email=hc@local -c user.name=harness-check "$@"; }
sfrt() { bash "$SFRT" --tree "$SFR" "$@" 2>/dev/null; }
sfdelta() { (cd "$SFR" && bash "$SFTD" "$SFBASE" "$1" 2>/dev/null); }
sfis() { [ "$2" = "$3" ] && ok "$1" || fail "$1: got '${2//$'\n'/;}', want '${3//$'\n'/;}'"; }   # sfis <description> <got> <want>
sfg init -q; sfg config core.excludesFile /dev/null; mkdir -p "$SFR/src" "$SFR/docs" "$SFR/gen dir/deep" "$SFR/pages"
for SFF in src/a.ts src/old.ts src/del.ts "src/my file.ts" docs/api.xml docs/other.xml "gen dir/a.txt" "gen dir/deep/del.txt" "gen dir/ren.txt" 'pages/[id].ts' .claude/h.md; do
  printf 'one\ntwo\nthree of %s\n' "$SFF" > "$SFR/$SFF"; done
printf 'B\000\001one' > "$SFR/src/b.bin"; sfg add -A -f; sfg commit -qm base; SFBASE=$(sfg rev-parse HEAD)
# the source change: an edit, a rename (staged), a deletion, a binary file, untracked files, paths with spaces and brackets, .claude/
for SFF in src/a.ts "src/my file.ts" 'pages/[id].ts' .claude/h.md; do printf 'more\n' >> "$SFR/$SFF"; done
printf 'B\000\001two' > "$SFR/src/b.bin"; sfg mv src/old.ts src/moved.ts; rm "$SFR/src/del.ts"
printf 'n\n' > "$SFR/src/new.ts"; printf 'n\n' > "$SFR/src/new file.ts"; printf 'n\n' > "$SFR/.claude/new.md"

# The snapshot block and the hash line as guides/adversarial-review.md had them before review-tree.sh, verbatim:
# a case file written then must still compare equal.
SFOLD_SNAP=$(cat <<'SFEOF'
cd "$(git rev-parse --show-toplevel)" && rm -rf "$D" && mkdir -p "$D/files"
git diff "$BASE" -- . ':!.claude' > "$D/diff.patch"
git -c core.quotePath=false diff --no-renames --name-only -z "$BASE" -- . ':!.claude' \
  | while IFS= read -r -d '' f; do
      mkdir -p "$D/files/$(dirname -- "$f")"
      git diff "$BASE" -- "$f" > "$D/files/$f.patch"
    done
(cd "$D/files" && find . -type f -name '*.patch' -print0 | sort -z | xargs -0 -r sha256sum) \
  > "$D/tracked.sha256"
git ls-files --others --exclude-standard -z -- . ':!.claude' | sort -z \
  | xargs -0 -r sha256sum > "$D/untracked.sha256"
SFEOF
)
SFOLD_HASH=$(cat <<'SFEOF'
cd "$(git rev-parse --show-toplevel)" && { git diff "$BASE" -- . ':!.claude'; git ls-files --others --exclude-standard -z -- . ':!.claude' | sort -z | xargs -0 -r sha256sum; } | sha256sum
SFEOF
)
sfold_hash() { (cd "$SFR" && BASE="$SFBASE" bash -c "$SFOLD_HASH"); }
sfsame() { # sfsame <label>: old and new give the same bytes, with whatever project.md is there now
  rm -rf "$SFT/old" "$SFT/new"; (cd "$SFR" && D="$SFT/old" BASE="$SFBASE" bash -c "$SFOLD_SNAP") >/dev/null 2>&1
  sfrt snapshot "$SFBASE" "$SFT/new"
  { [ -f "$SFT/old/files/src/moved.ts.patch" ] && [ -s "$SFT/old/untracked.sha256" ] && diff -r "$SFT/old" "$SFT/new" >/dev/null 2>&1; } \
    && ok "review-tree snapshot: the bytes of the old block ($1)" || fail "review-tree snapshot differs from the old block ($1)"
  sfis "review-tree hash: the old one-liner's value ($1)" "$(sfrt hash "$SFBASE")" "$(sfold_hash)"
}
sfsame "no project.md"
sfproject '{"shared_branches": ["main"], "generated_paths": null}'; sfsame "null key"
sfproject '{"generated_paths": [], "test_paths": []}'; sfsame "empty list"
sfis "review-tree pathspec without the key: .claude/ only" "$(sfrt pathspec)" "':!.claude'"
sfis "review-tree pathspec --generated without the key: one empty line" "$(sfrt pathspec --generated; echo "rc $?")" "$(printf '\nrc 0')"
sfis "review-tree excluded without the key: nothing" "$(sfrt excluded "$SFBASE"; echo "rc $?")" "rc 0"
sfis "review-tree diff: the readiness command's bytes" "$(sfrt diff "$SFBASE" --stat)" "$(sfg diff --stat "$SFBASE" -- . ':!.claude')"
sfis "review-tree diff --cached: the index against the base" "$(sfrt diff --cached "$SFBASE")" "$(sfg diff --cached "$SFBASE" -- . ':!.claude')"
sfis "review-tree untracked: without .claude/" "$(sfrt untracked)" "$(printf 'src/new file.ts\nsrc/new.ts')"
sfis "review-tree runs in the top folder, whatever folder it is called from" "$(cd "$SFR/src" && bash "$SFRT" hash "$SFBASE" 2>/dev/null)" "$(sfold_hash)"
rm -rf "$SFT/rel"; (cd "$SFT" && sfrt snapshot "$SFBASE" rel)
diff -r "$SFT/old" "$SFT/rel" >/dev/null 2>&1 && ok "review-tree snapshot: a relative folder is the caller's" || fail "review-tree snapshot: a relative folder is not taken from the caller's folder"
mkdir -p "$SFT/mine"; printf 'x\n' > "$SFT/mine/keep"; sfrt snapshot "$SFBASE" "$SFT/mine"; SFRC=$?
{ [ "$SFRC" = 2 ] && [ -f "$SFT/mine/keep" ]; } && ok "review-tree snapshot refuses a folder that holds anything but a snapshot" || fail "review-tree snapshot over a folder of other files: rc $SFRC, or its file is gone"
for SFC in "diff nosuchref" "hash" "snapshot $SFBASE" "bogus" "diff $SFBASE --bogus" "pathspec --bogus"; do
  SFO=$(sfrt $SFC); SFRC=$?; [ "$SFRC$SFO" = 2 ] && ok "review-tree $SFC: exit 2, no stdout" || fail "review-tree $SFC: rc $SFRC, stdout '$SFO'"
done
# an empty diff: the snapshot works, and tree-delta then lists only what came later
sfg stash -q -u; sfrt snapshot "$SFBASE" "$SFT/empty"; SFRC=$?; printf 'later\n' > "$SFR/src/later.ts"; SFO=$(sfdelta "$SFT/empty"); rm -f "$SFR/src/later.ts"; sfg stash pop -q --index
sfis "review-tree snapshot of an empty diff, then tree-delta: only the later file" "$SFRC $SFO" "0 code${SFTAB}src/later.ts"

# with the key: an edit, a deletion, a rename and a new file under generated paths are out of everything, and listed
SFKEY='{"generated_paths": ["docs/api.xml", "gen dir/**"], "test_paths": ["Api.UnitTests/**"]}'
sfproject "$SFKEY"; SFHASH=$(sfrt hash "$SFBASE")
sfis "hash with the key on a tree with no generated change: today's value" "$SFHASH" "$(sfold_hash)"
sfrt snapshot "$SFBASE" "$SFT/before"
printf 'more\n' >> "$SFR/docs/api.xml"; rm "$SFR/gen dir/deep/del.txt"; sfg mv "gen dir/ren.txt" "gen dir/ren2.txt"; printf 'n\n' > "$SFR/gen dir/new one.txt"
sfis "hash does not see generated changes" "$(sfrt hash "$SFBASE")" "$SFHASH"
[ "$(sfold_hash)" != "$SFHASH" ] && ok "fixture: the old hash does see them" || fail "fixture: the generated changes do not change the old hash"
sfrt snapshot "$SFBASE" "$SFT/after"
{ [ -s "$SFT/before/diff.patch" ] && diff -r "$SFT/before" "$SFT/after" >/dev/null 2>&1; } && ok "snapshot does not see generated changes" || fail "snapshot sees generated changes"
for SFC in "diff $SFBASE" "diff --stat $SFBASE" "diff --cached $SFBASE" untracked; do
  SFO=$(sfrt $SFC); { [ -n "$SFO" ] && ! printf '%s' "$SFO" | grep -qE 'api\.xml|gen dir'; } && ok "review-tree ${SFC/$SFBASE/<base>} leaves generated files out" || fail "review-tree $SFC lists a generated file, or nothing"
done
sfis "excluded lists every generated change, .claude/ not among them" "$(sfrt excluded "$SFBASE")" "$(printf 'docs/api.xml\ngen dir/deep/del.txt\ngen dir/new one.txt\ngen dir/ren.txt\ngen dir/ren2.txt')"
sfis "tree-delta leaves generated files out" "$(sfdelta "$SFT/before")" ""
SFO=$(sfdelta "$SFT/none"); { printf '%s\n' "$SFO" | grep -qxF "code${SFTAB}src/a.ts" && ! printf '%s' "$SFO" | grep -qE 'api\.xml|gen dir'; } \
  && ok "tree-delta without a snapshot leaves generated files out" || fail "tree-delta without a snapshot: '${SFO//$'\n'/;}'"
# a key added in mid-review: the old snapshot still holds the generated files, which are no change since
sfproject '{}'; sfrt snapshot "$SFBASE" "$SFT/nokey"; sfproject "$SFKEY"
{ [ -f "$SFT/nokey/files/docs/api.xml.patch" ] && [ -z "$(sfdelta "$SFT/nokey")" ]; } && ok "tree-delta: a key added after the snapshot lists nothing" || fail "tree-delta after the key was added: '$(sfdelta "$SFT/nokey" | paste -sd';')'"
(cd "$SFR" && bash "$SFTD" --hunks "$SFBASE" "$SFT/before" docs/api.xml) >"$SFT/o" 2>/dev/null; SFRC=$?
{ [ "$SFRC" = 2 ] && [ ! -s "$SFT/o" ]; } && ok "tree-delta --hunks refuses a generated file (the prover mutates nothing there)" || fail "tree-delta --hunks on a generated file: rc $SFRC"
sfis "pathspec prints the excludes, quoted" "$(sfrt pathspec)" "':!.claude' ':(exclude,glob)docs/api.xml' ':(exclude,glob)gen dir/**'"
sfis "pathspec --generated prints the project's only" "$(sfrt pathspec --generated)" "':(exclude,glob)docs/api.xml' ':(exclude,glob)gen dir/**'"
sfis "pathspec pasted into git diff gives review-tree's diff" "$(cd "$SFR" && eval "git diff $SFBASE -- . $(sfrt pathspec)")" "$(sfrt diff "$SFBASE")"
sfproject '{"generated_paths": ["it'"'"'s/$(x).xml"]}'
sfis "pathspec quotes a quote" "$(sfrt pathspec --generated)" "':(exclude,glob)it'\\''s/\$(x).xml'"

# excluded names every file the --generated excludes hide, .claude/ included: Reviewer, the hunters and the judge
# get only those, and see .claude/ otherwise. Shown + excluded = changed, with no file in both.
mkdir -p "$SFR/src/gen" "$SFR/.claude/gen"; for SFF in src/gen/a .claude/gen/h.md .claude/k.md; do printf 'n\n' > "$SFR/$SFF"; done
sfnames() { { git diff --no-renames --name-only -z "$SFBASE" -- "$@"; git ls-files --others --exclude-standard -z -- "$@"; } | tr '\0' '\n' | LC_ALL=C sort -u; }
sftie() { # sftie <glob> <path that excluded must print...>
  local g="$1" f shown out; shift; sfproject "{\"generated_paths\": [\"$g\"]}"
  out=$(sfrt excluded "$SFBASE"); shown=$(cd "$SFR" && eval "sfnames . $(sfrt pathspec --generated)")
  for f in "$@"; do printf '%s\n' "$out" | grep -qxF "$f" && ok "excluded with '$g' lists $f" || fail "excluded with '$g' does not list $f: '${out//$'\n'/;}'"; done
  sfis "with '$g': files shown + files excluded = files changed" "$(printf '%s\n%s\n' "$shown" "$out" | grep . | LC_ALL=C sort)" "$(cd "$SFR" && sfnames .)"
}
sftie '**/gen/**' .claude/gen/h.md src/gen/a
sftie '.claude/**' .claude/gen/h.md .claude/k.md .claude/h.md
sftie 'gen dir/**' "gen dir/ren.txt" "gen dir/new one.txt"
rm -r "$SFR/src/gen" "$SFR/.claude/gen" "$SFR/.claude/k.md"

# a git that fails stops every subcommand: a hash without its diff or an empty list would read as an answer
SFGIT=$(command -v git); mkdir -p "$SFT/bin"
printf '#!/usr/bin/env bash\ncase " $* " in *" $SFBREAK "*) echo "fatal: broken" >&2; exit 128 ;; esac\nexec "%s" "$@"\n' "$SFGIT" > "$SFT/bin/git"; chmod +x "$SFT/bin/git"
sfproject "$SFKEY"
sfbreak() { # sfbreak <git words that fail> <subcommand...>
  local w="$1" o rc; shift; o=$(SFBREAK="$w" PATH="$SFT/bin:$PATH" bash "$SFRT" --tree "$SFR" "$@" 2>"$SFT/e"); rc=$?
  { [ "$rc$o" = 2 ] && grep -q '^review-tree: ' "$SFT/e"; } && ok "git $w fails: review-tree $1 exits 2, says so, prints nothing" || fail "git $w fails: review-tree $1 rc $rc, stdout '${o//$'\n'/;}', stderr '$(head -1 "$SFT/e")'"
}
sfbreak diff diff "$SFBASE"; sfbreak ls-files untracked
for SFC in diff ls-files; do sfbreak $SFC hash "$SFBASE"; sfbreak $SFC excluded "$SFBASE"; sfbreak $SFC snapshot "$SFBASE" "$SFT/broken"; done
sfbreak --name-only snapshot "$SFBASE" "$SFT/broken"; sfbreak "-- src/a.ts" snapshot "$SFBASE" "$SFT/broken"
[ "$(sfdelta "$SFT/broken" | head -1)" = '# no snapshot' ] && ok "tree-delta takes a snapshot that failed half-way for none" || fail "tree-delta compares with a snapshot that failed half-way"
sfrt snapshot "$SFBASE" "$SFT/broken"; SFRC=$?; rm -rf "$SFT/after"; sfrt snapshot "$SFBASE" "$SFT/after"
{ [ "$SFRC" = 0 ] && diff -r "$SFT/after" "$SFT/broken" >/dev/null 2>&1; } && ok "review-tree snapshot replaces its own half-done one" || fail "review-tree snapshot over its own half-done one: rc $SFRC, or not the same bytes"
sfrt snapshot "$SFBASE" "$SFT/broken"; SFRC=$?; [ "$SFRC" = 0 ] && ok "review-tree snapshot replaces a finished one" || fail "review-tree snapshot over a finished one: rc $SFRC"
mkdir "$SFT/bare"; sfrt snapshot "$SFBASE" "$SFT/bare"; SFRC=$?; [ "$SFRC" = 0 ] && ok "review-tree snapshot takes an empty folder" || fail "review-tree snapshot into an empty folder: rc $SFRC"
for SFC in files/keep diff.patch; do
  rm -rf "$SFT/theirs"; mkdir -p "$SFT/theirs/files"; [ "$SFC" = diff.patch ] && rmdir "$SFT/theirs/files"; printf 'x\n' > "$SFT/theirs/$SFC"
  SFO=$(bash "$SFRT" --tree "$SFR" snapshot "$SFBASE" "$SFT/theirs" 2>&1); SFRC=$?
  { [ "$SFRC" = 2 ] && [ "$(cat "$SFT/theirs/$SFC" 2>/dev/null)" = x ] && printf '%s' "$SFO" | grep -qF 'remove it yourself'; } \
    && ok "review-tree snapshot refuses a folder holding only $SFC, and says what to remove" || fail "review-tree snapshot over a folder holding only $SFC: rc $SFRC, '$SFO'"
done

# the same for tree-delta.sh: an empty or short list would read as "nothing changed since"
sftdfail() { # sftdfail <label> <git words that fail, or ""> <tree-delta args...>
  local l="$1" w="${2:-no such words}" o rc; shift 2; o=$(cd "$SFR" && SFBREAK="$w" PATH="$SFT/bin:$PATH" bash "$SFTD" "$@" 2>"$SFT/e"); rc=$?
  { [ "$rc$o" = 2 ] && grep -q '^tree-delta: git failed' "$SFT/e"; } && ok "tree-delta exits 2, says so, prints nothing: $l" || fail "tree-delta, $l: rc $rc, stdout '${o//$'\n'/;}', stderr '$(head -1 "$SFT/e")'"
}
for SFC in "diff --no-renames" ls-files "-- src/a.ts" "-- . :!.claude"; do sftdfail "git $SFC fails" "$SFC" "$SFBASE" "$SFT/before"; done
for SFC in "diff --no-renames" ls-files; do sftdfail "git $SFC fails, no snapshot" "$SFC" "$SFBASE" "$SFT/none"; done
for SFC in "diff --no-renames" "diff --quiet" "diff $SFBASE" --others --error-unmatch; do sftdfail "--hunks, git ${SFC/$SFBASE/<base>} fails" "$SFC" --hunks "$SFBASE" "$SFT/before" src/a.ts; done
sfproject '{}'   # without the key --hunks makes fewer git calls: each has to be checked by itself
for SFC in --others --no-index; do sftdfail "--hunks on an untracked file, git $SFC fails" "$SFC" --hunks "$SFBASE" "$SFT/none" src/new.ts; done
sfproject "$SFKEY"
chmod 000 "$SFR/src/a.ts" "$SFR/src/new.ts"
if [ -r "$SFR/src/a.ts" ]; then echo "  SKIP  tree-delta on an unreadable file (this user reads everything)"; else
  sftdfail "an unreadable tracked file" "" "$SFBASE" "$SFT/before"
  sftdfail "--hunks, an unreadable tracked file" "" --hunks "$SFBASE" "$SFT/before" src/a.ts
  sftdfail "--hunks, an unreadable untracked file" "" --hunks "$SFBASE" "$SFT/none" src/new.ts
fi
chmod 644 "$SFR/src/a.ts" "$SFR/src/new.ts"
sfis "tree-delta --hunks on an untracked file: git diff --no-index's exit 1 is no failure" \
  "$(cd "$SFR" && bash "$SFTD" --hunks "$SFBASE" "$SFT/none" src/new.ts 2>/dev/null; echo "rc $?")" "$(printf '@@ -0,0 +1 @@\n+n\nrc 0')"

# an invalid list stops the step: never read as "exclude nothing"
sfbad() { # sfbad <label>: review-tree.sh diff and tree-delta.sh both exit 2, stdout empty, a message on stderr
  local o rc o2 rc2
  o=$(bash "$SFRT" --tree "$SFR" diff "$SFBASE" 2>"$SFT/e1"); rc=$?; o2=$(cd "$SFR" && bash "$SFTD" "$SFBASE" "$SFT/before" 2>"$SFT/e2"); rc2=$?
  { [ "$rc$rc2$o$o2" = 22 ] && grep -q 'project.md' "$SFT/e1" && grep -q 'project.md' "$SFT/e2"; } && ok "invalid list stops both scripts: $1" || fail "invalid list $1: review-tree rc $rc, tree-delta rc $rc2, stdout $((${#o} + ${#o2})) bytes, stderr '$(head -1 "$SFT/e1")'"
}
for SFC in /abs a/../b .. :x '!x' '*' '**' '**/*.cs' '' . './**'; do sfproject "{\"generated_paths\": [\"$SFC\"]}"; sfbad "'$SFC'"; done
sfproject '{"generated_paths": "docs/api.xml"}'; sfbad "a string, not a list"
sfproject '{"generated_paths": ["docs/api.xml", 3]}'; sfbad "a number in the list"
sfproject '{"generated_paths": ["docs/api.xml",]}'; sfbad "JSON that does not parse"
printf '```json harness\n{"generated_paths": ["docs/api.xml"]}\n' > "$SFT/.claude/project.md"; sfbad "a block that never closes"
sfproject '{"test_paths": ["**"]}'; SFO=$(cd "$SFR" && bash "$SFTD" "$SFBASE" "$SFT/before" 2>/dev/null); SFRC=$?
sfis "an invalid test_paths stops tree-delta" "$SFRC$SFO" 2

# test_paths: a helper and a project file in a test folder the harness does not know; the globs mean what git's do
mkdir -p "$SFR/Api.UnitTests/Helpers" "$SFR/ApiXUnitTests" "$SFR/qa/x/y" "$SFR/qa/é"
for SFF in Api.UnitTests/Helpers/Fake.cs Api.UnitTests/Api.UnitTests.csproj Api.UnitTests/README.md ApiXUnitTests/a.cs qa/one.cs qa/x/two.cs qa/x/y/three.cs qa/x/y/t1.sql qa/x/y/t2.sql qa/é/two.cs; do printf 'x\n' > "$SFR/$SFF"; done
sfkind() { sfdelta "$SFT/before" | grep -F "$SFTAB$1" | cut -f1; }
for SFF in Api.UnitTests/Helpers/Fake.cs Api.UnitTests/Api.UnitTests.csproj; do
  sfproject "$SFKEY"; sfis "test_paths: $SFF is test" "$(sfkind "$SFF")" test
  sfproject '{}'; sfis "without test_paths: $SFF is code" "$(sfkind "$SFF")" code
done
sfproject "$SFKEY"; sfis "test_paths: a dot is a dot" "$(sfkind ApiXUnitTests/a.cs)" code
sfis "test_paths: Markdown stays doc" "$(sfkind Api.UnitTests/README.md)" doc
for SFC in 'qa/*.cs' 'qa/**/*.cs' '**/y/**' 'qa/x' 'qa/x/' 'qa/?/two.cs' 'qa/x/y/t[0-9].sql' 'qa/x/y/t[!1].sql' '[q]a/x/**' 'qa/[!z]/two.cs' 'qa/é/*' 'qa[!z]x/two.cs' 'qa/x/y/t[[:digit:]].sql' 'qa/x/y/t[![:alpha:]].sql'; do
  sfproject "{\"test_paths\": [\"$SFC\"]}"
  SFO=$(LC_ALL=C.UTF-8; export LC_ALL; sfdelta "$SFT/before" | grep "^test$SFTAB" | cut -f2)   # git matches bytes in any locale
  sfis "test_paths '$SFC' matches what git's glob matches" "$SFO" "$(sfg -c core.quotePath=false ls-files --others -- ":(glob)$SFC" | LC_ALL=C sort)"
done
rm -rf "$SFT"

# the agents that may run git only get the excludes in their brief; the gate lets them use them
for SFC in fact-checker adversarial-reviewer review-judge; do
  node -e 'process.stdout.write(JSON.stringify({agent_type:process.argv[1],tool_name:"Bash",cwd:process.argv[2],tool_input:{command:process.argv[3]}}))' \
    "$SFC" "$ROOT" "git diff abc123 -- . ':!.claude' ':(exclude,glob)docs/api.xml' ':(exclude,glob)gen dir/**'" | CLAUDE_PROJECT_DIR="$ROOT" bash "$H/hooks/review-bash-gate.sh" >/dev/null 2>&1 \
    && ok "review-bash-gate lets $SFC add the excludes to git diff" || fail "review-bash-gate denies $SFC a git diff with the excludes"
  node -e 'process.stdout.write(JSON.stringify({agent_type:process.argv[1],tool_name:"Bash",cwd:process.argv[2],tool_input:{command:process.argv[3]}}))' \
    "$SFC" "$ROOT" "git -C $ROOT diff abc123 -- . ':(exclude,glob)docs/api.xml'" | CLAUDE_PROJECT_DIR="$ROOT" bash "$H/hooks/review-bash-gate.sh" >/dev/null 2>&1 \
    && ok "review-bash-gate lets $SFC run it with git -C <root>" || fail "review-bash-gate denies $SFC git -C <root> diff with the excludes"
done
SFO=$(grep -rlF "':!.claude'" "$H/agents" "$H/guides" "$H/commands" | sed 's|.*/||' | paste -sd' ')
sfis "the exclude is hard-coded in fact-checker.md only (its default without a brief's exclude:)" "$SFO" fact-checker.md
sftext() { # sftext <file under $H> <token...>: the file names each token, line breaks aside
  local f="$1" t s; shift; s=$(tr '\n' ' ' < "$H/$f" | sed 's/  */ /g')
  for t in "$@"; do case "$s" in *"$t"*) ok "$f names '$t'" ;; *) fail "$f never names '$t'" ;; esac; done
}
sftext guides/adversarial-review.md 'review-tree.sh --tree <tree> snapshot "$BASE" "$D"' 'review-tree.sh --tree <tree> hash "$BASE"' 'exclude: <review-tree.sh pathspec --generated, or none>' \
  'review-tree.sh --tree <tree> excluded "$BASE"' 'changed, not reviewed: listed in `generated_paths`' ' excluded: [] '
[ "$(tr '\n' ' ' < "$H/guides/adversarial-review.md" | sed 's/  */ /g' | grep -oF 'exclude: <review-tree.sh pathspec --generated, or none>' | wc -l)" = 2 ] \
  && ok "both capsules, hunt and judge, carry exclude:" || fail "the hunt and judge capsules do not both carry exclude:"
sftext guides/adversarial-review.md 'Exit 2 stops the review: final `BLOCKED` with its message, no round on a missing snapshot'
sftext commands/adversarial-review.md 'review-tree.sh --tree <tree> hash <base>' 'Exit 2: stop, final `BLOCKED` with its message; an empty hash is not a changed tree'
sftext agents/readiness.md 'review-tree.sh --tree <source_tree> diff <base> --stat' 'review-tree.sh --tree <source_tree> untracked' 'review-tree.sh --tree <source_tree> hash <base>' \
  'review-tree.sh --tree <source_tree> excluded <base>' 'review-tree.sh --tree <source_tree> pathspec' 'review-tree.sh --tree <source_tree> snapshot' '`exclude:`' 'changed, not reviewed: listed in `generated_paths`'
sftext agents/fact-checker.md 'exclude: ' 'are read from the repository root' "\`':!.claude'\` without one"
sftext agents/test-prover.md 'review-tree.sh --tree <worktree> diff --cached <base>' '`test_paths`'
for SFC in adversarial-reviewer review-judge reviewer; do sftext "agents/$SFC.md" '`exclude:`' 'git -C <repository root> diff <base> -- . <exclude>'; done
sftext guides/ai-workflow.md '`exclude: <review-tree.sh pathspec --generated, or none>`' 'review-tree.sh excluded <base>' 'changed, not reviewed: listed in `generated_paths`'
if [ "$H" = "$ROOT/core" ]; then
  sed -n '/^```json harness$/,/^```$/p' "$ROOT/project-template/project.md" | sed '1d;$d' \
    | node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));process.exit(j.generated_paths===null&&j.test_paths===null?0:1)' 2>/dev/null \
    && ok "project template: generated_paths and test_paths, both null" || fail "project template lacks \"generated_paths\": null or \"test_paths\": null"
  SFO=$(tr '\n' ' ' < "$ROOT/project-template/project.md" | sed 's/  */ /g')
  for SFC in '- `generated_paths`:' '- `test_paths`:' 'changed, not reviewed: listed in `generated_paths`'; do
    case "$SFO" in *"$SFC"*) ok "project template documents '$SFC'" ;; *) fail "project template lacks '$SFC'" ;; esac
  done
else
  echo "  SKIP  the template's generated_paths and test_paths (source repo only)"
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
