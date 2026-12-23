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

# ---- part 2 (Task 3): test-verdict.cjs judges a suite with known failures ----
SFT=$(mktemp -d); SFT=$(cd "$SFT" && pwd -P); mkdir -p "$SFT/.claude/scripts" "$SFT/.claude/hooks/lib" "$SFT/.claude/project" "$SFT/cwd" "$SFT/out"
cp "$H/scripts/test-verdict.cjs" "$SFT/.claude/scripts/" 2>/dev/null; cp "$H/hooks/lib/review-paths.cjs" "$SFT/.claude/hooks/lib/"
SFTV="$SFT/.claude/scripts/test-verdict.cjs"; SFNAMES="$SFT/.claude/project/known-failures.txt"
SFKF='{"known_failures": {"file": ".claude/project/known-failures.txt", "failed": "^  Failed (.+) \\[[^\\]]*\\]$", "summary": "^ *Failed: *(\\d+)",
  "total": "^ *Total tests: *(\\d+)", "min_total": 90, "broken": "error (CS|MSB)\\d+|Test Run Aborted"}}'
sfkf() { sfproject "$(printf '%s' "$SFKF" | node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));new Function("k",process.argv[1])(j.known_failures);console.log(JSON.stringify(j))' "$1")"; }   # sfkf <js on k>: the key, changed
sfrun() { # sfrun <file> <failures the summary counts, - = no summary line> <total> <failed name...>: one test project's output
  local f="$SFT/out/$1" s="$2" t="$3" n; shift 3
  { echo 'Starting test execution, please wait...'; for n in "$@"; do printf '  Failed %s [12 ms]\n  Error Message:\n   expected 1\n' "$n"; done
    echo "Total tests: $t"; [ "$s" = - ] || echo "     Failed: $s"; } >> "$f"
}
sftvc() { # sftvc <description> <want exit> <command> <pattern the output has | !pattern it has not>...: flags in SFVF; the verdict is the last line
  local d="$1" w="$2" c="$3" rc last p bad=""; shift 3
  SFO=$(cd "$SFT/cwd" && node "$SFTV" ${SFVF:-} --cmd "$c" 2>&1); rc=$?; last=$(printf '%s\n' "$SFO" | tail -1)
  [ "$rc" = "$w" ] || bad="exit $rc, want $w"
  case "$w$last" in '0verdict: PASS' | [12]'verdict: FAIL ('?*')') ;; *) bad="$bad; last line '$last'" ;; esac
  for p in "$@"; do case "$p" in
    !*) printf '%s\n' "$SFO" | grep -qE -- "${p#!}" && bad="$bad; has '${p#!}'" ;;
    *) printf '%s\n' "$SFO" | grep -qE -- "$p" || bad="$bad; lacks '$p'" ;;
  esac; done
  [ -z "$bad" ] && ok "test-verdict: $d" || fail "test-verdict: $d: ${bad#; }"
}
sftv() { local d="$1" w="$2" f="$3" x="$4"; shift 4; sftvc "$d" "$w" "cat '$SFT/out/$f'; exit $x" "$@"; }   # sftv <description> <want exit> <fixture> <the command's exit> <pattern>...
printf '# fail before any change\r\nApi.Cart.Adds\n\n  Api.Cart.Parses(s: "C# 1")  \n' > "$SFNAMES"; sfproject "$SFKF"
SFN1=Api.Cart.Adds; SFN2='Api.Cart.Parses(s: "C# 1")'
sfrun none 0 100; sfrun known 2 100 "$SFN1" "$SFN2"; sfrun new 3 100 "$SFN1" "$SFN2" Api.Cart.Fresh; sfrun onenew 1 100 Api.Cart.Fresh
sfrun broken 2 100 "$SFN1" "$SFN2"; echo 'src/A.cs(3,1): error CS1002: ; expected' >> "$SFT/out/broken"
sfrun newbroken 1 100 Api.Cart.Fresh; echo 'Test Run Aborted.' >> "$SFT/out/newbroken"
sfrun two 2 60 "$SFN1" "$SFN2"; { cat "$SFT/out/two"; echo 'B.cs(1,1): error CS0103: no such name'; } > "$SFT/out/twobroken"
sfrun twowhole 1 60 "$SFN1"; sfrun twowhole 1 40 "$SFN2"
sfrun miscount 3 100 "$SFN1" "$SFN2"; sfrun nosummary - 100 "$SFN1" "$SFN2"; sfrun gone 1 100 "$SFN1"; sfrun few 1 3 "$SFN1"
sed "s/^  Failed.*/  $(printf '\033')[31;1mFailed&$(printf '\033')[0m/; s/Failed  Failed/Failed/; s/\$/$(printf '\r')/" "$SFT/out/known" > "$SFT/out/colour"

sftv "exit 0, no failed name → 0" 0 none 0 '^known failures: 0$' '^new failures: 0$'
sftv "exit 1, recorded names only, a whole run → 0" 0 known 1 '^known failures: 2$' '^new failures: 0$' "^ +$SFN1\$" '!RECORDED BUT'
sftv "a new name → 1, named" 1 new 1 '^new failures: 1$' '^ +Api\.Cart\.Fresh$' '^known failures: 2$' '^verdict: FAIL \(1 new failure\)$'
sftv "exit 0 with an unrecorded failed name → 1" 1 onenew 0 '^ +Api\.Cart\.Fresh$'
sftv "recorded names and a broken line → 2" 2 broken 1 '^verdict: .*error CS1002' '!RECORDED BUT'
sftv "exit 0 with recorded names (a pipe hid the exit) in a broken run → 2" 2 broken 0 '^verdict: .*error CS1002'
sftv "a new name in a broken run → 1, both reasons" 1 newbroken 1 '^verdict: FAIL \(1 new failure; .*Test Run Aborted'
sftv "two projects, one does not compile, with a broken line → 2" 2 twobroken 1 '^verdict: .*error CS0103'
sftv "two projects, one does not compile, no broken line → 2" 2 two 1 '^verdict: .*60.*90'
sftv "two whole projects: summaries and totals add up → 0" 0 twowhole 1 '^known failures: 2$'
sftv "the summary counts 3, 2 names matched → 2" 2 miscount 1 '^verdict: .*3.*2'
sftv "exit 1, no summary line → 2" 2 nosummary 1 '^verdict: .*summary'
sftv "colour codes and CRLF → 0" 0 colour 1 '^known failures: 2$'
sftv "a recorded name that did not fail → 0, listed" 0 gone 1 '^RECORDED BUT NOT FAILING: 1$' '^ +Api\.Cart\.Parses\(s: "C# 1"\)$'
sftv "exit 0: every recorded name listed" 0 none 0 '^RECORDED BUT NOT FAILING: 2$'
sftv "a total under min_total without --partial → 2" 2 few 1 '^verdict: .*3.*90'
sfrun zero 0 100; sfrun quiet - 100; sfrun unmatched 3 100; sfrun oddcount '1,845' 100
sftv "exit 1, no failed name, summary 0, a whole total → 2" 2 zero 1 '^verdict: FAIL \(.*exited 1.*no recorded failure explains' '!RECORDED BUT'
sftv "exit 0, no failed name, the summary counts 3 → 2" 2 unmatched 0 '^verdict: .*counts 3 failed.*matched 0' '!RECORDED BUT'
sfkf 'k.summary="^ *Failed: *(\\S+)"'; sftv "exit 0, a summary count that is no plain number → 2" 2 oddcount 0 '^verdict: .*plain number.*1,845'; sfproject "$SFKF"
sftv "exit 0, no failed name, summary 0 → 0" 0 zero 0 '^new failures: 0$'
sftv "exit 0, no summary line → 0" 0 quiet 0 '^new failures: 0$'
SFVF=--partial; sftv "--partial: exit 1 without a failed name → 2" 2 zero 1 'no recorded failure explains'
sftv "--partial: exit 0, the summary counts 3 → 2" 2 unmatched 0 'counts 3 failed.*matched 0'; SFVF=
SFVF=--partial; sftv "--partial: no min_total, no RECORDED list → 0" 0 few 1 '^known failures: 1$' '!RECORDED BUT'
sftv "--partial still needs the counts to agree → 2" 2 miscount 1 '^verdict: .*3.*2'; SFVF=
sftvc "the command killed by SIGKILL → 2" 2 "cat '$SFT/out/known'; kill -9 \$\$" '^verdict: .*SIGKILL'
sftvc "a runner killed under the shell (exit 137) → 2" 2 "cat '$SFT/out/known'; bash -c 'kill -9 \$\$'; exit \$?" '^verdict: .*SIGKILL'
sftvc "names on stderr count" 1 "cat '$SFT/out/onenew' >&2; exit 1" '^ +Api\.Cart\.Fresh$'
sftvc "stdin is closed" 0 "cat; cat '$SFT/out/none'"
# exit 0 is judged too: a pipe or a `;` hides the exit code of what broke
sftvc "exit 0: a compile error behind a pipe → 2" 2 'echo "x.cs: error CS1002: bad" | tee l' '^verdict: .*error CS1002'
sftvc "exit 0: a broken line in a run that is whole by its counts → 2" 2 "echo 'x.cs: error CS1002: bad'; cat '$SFT/out/none'" '^verdict: .*error CS1002' '!no test ran' '!RECORDED BUT'
sfrun small 0 40; sftvc "exit 0: a project that does not compile, then a green one → 2" 2 "(echo 'x.cs: error CS1002: bad'; exit 1); cat '$SFT/out/small'" '^verdict: .*error CS1002.*40.*90'
sftv "exit 0: the total alone under min_total → 2" 2 small 0 '^verdict: FAIL \(40 .*min_total 90\)$' '!RECORDED BUT'
sftvc "exit 0: an aborted run behind a pipe → 2" 2 '(echo "Test Run Aborted."; exit 1) | cat' '^verdict: .*Test Run Aborted'
sftvc "exit 0 and no output → 2" 2 true '^verdict: FAIL \(no test ran'
sfrun nil 0 0; SFVF=--partial; sftvc "--partial: exit 0 and no output → 2" 2 true '^verdict: FAIL \(no test ran'
sftv "--partial: a total of 0 → 2" 2 nil 0 '^verdict: FAIL \(no test ran'
sftvc "--partial: exit 0 with a broken line → 2" 2 "echo 'x.cs: error CS1002: bad'; cat '$SFT/out/small'" '^verdict: .*error CS1002'
sftv "--partial: exit 0, a small total → 0" 0 small 0 '^new failures: 0$'; SFVF=
sftv "a new failure in a whole run still lists the recorded names that passed" 1 onenew 1 '^RECORDED BUT NOT FAILING: 2$'
sftvc "a line too long to hold → 2, with a verdict" 2 "cat '$SFT/out/known'; head -c 70000000 /dev/zero | tr '\\0' x; exit 1" '^verdict: .*line'
printf 'global.setInterval = () => { throw new Error("boom"); };\n' > "$SFT/boom.cjs"
SFO=$(cd "$SFT/cwd" && node -r "$SFT/boom.cjs" "$SFTV" --cmd "sleep 1 & cat '$SFT/out/known'; exit 1" 2>/dev/null); sfis "test-verdict: an uncaught error is exit 2 with a verdict line" "$? $(printf '%s\n' "$SFO" | tail -1)" '2 verdict: FAIL (boom)'
export TEST_VERDICT_DRAIN_MS=1500; sftvc "output still arriving when the wait ends → 2" 2 "(for i in \$(seq 60); do echo x; sleep 0.1; done) & cat '$SFT/out/known'; exit 1" '^verdict: .*still arriving'; unset TEST_VERDICT_DRAIN_MS
SFVF='--log run.log'; sftvc "a new name before 8 MB of output is found; only a 20-line tail is printed" 1 "cat '$SFT/out/onenew'; seq 1 1100000; exit 1" '^ +Api\.Cart\.Fresh$' '^1099981$' '!^1099980$'; SFVF=
sfis "test-verdict: --log, relative to the current folder, holds the whole output" "$({ cat "$SFT/out/onenew"; seq 1 1100000; } | cksum)" "$(cksum < "$SFT/cwd/run.log" 2>/dev/null)"
SFS=$SECONDS; sftvc "a process the command left behind does not hold the verdict" 0 "sleep 30 & cat '$SFT/out/known'; exit 1" '^known failures: 2$'
[ $((SECONDS - SFS)) -lt 15 ] && ok "test-verdict: … and it came within 15 s" || fail "test-verdict waited $((SECONDS - SFS)) s for a left-over process"

# what it cannot read is exit 2 naming it, and the command never runs
sfcfg() { rm -f "$SFT/cwd/ran"; sftvc "$1 → 2, naming it" 2 "touch ran; cat '$SFT/out/none'" "$2"; [ ! -e "$SFT/cwd/ran" ] || fail "test-verdict: $1: the command ran all the same"; }   # sfcfg <what is wrong> <pattern>
sfproject '{}'; sfcfg "no known_failures key" 'known_failures'
sfproject '{"known_failures": null}'; sfcfg "a null key" 'known_failures'
sfproject '{"known_failures": "x"}'; sfcfg "a key that is no object" 'known_failures'
sfproject '{"known_failures": {"file": "x",}}'; sfcfg "a block that does not parse" 'project\.md.*does not parse'
for SFC in file failed summary total min_total broken; do sfkf "delete k.$SFC"; sfcfg "no $SFC" "known_failures\\.$SFC"; done
for SFC in failed summary total broken; do sfkf "k.$SFC='(['"; sfcfg "an invalid $SFC regex" "known_failures\\.$SFC"; done
for SFC in failed summary total; do sfkf "k.$SFC='x'"; sfcfg "a $SFC regex without a group" "known_failures\\.$SFC"; done
sfkf 'k.min_total="90"'; sfcfg "min_total as a string" 'known_failures\.min_total'
sfkf 'k.file=".claude/project/none.txt"'; sfcfg "a missing names file" 'none\.txt'
sfproject "$SFKF"
rm -f "$SFT/.claude/hooks/lib/review-paths.cjs"; sfcfg "no hooks/lib/ beside the script" 'review-paths\.cjs'; cp "$H/hooks/lib/review-paths.cjs" "$SFT/.claude/hooks/lib/"
SFO=$(node "$SFTV" --cmd 2>&1); sfis "test-verdict: --cmd without a value is exit 2" "$?" 2
SFO=$(node "$SFTV" --partail --cmd true 2>&1); sfis "test-verdict: an unknown flag is exit 2" "$?" 2

# prover.cjs open brings the session root's harness files into a worktree that lacks them. $SFT is the
# root; the tree ignores .claude/, and its test prints one recorded failure, plus a new one when lib is changed
SFR="$SFT/tree"; mkdir -p "$SFR"; sfg init -q; sfg config core.excludesFile /dev/null
printf '.claude/\n' > "$SFR/.gitignore"; echo good > "$SFR/lib"; echo idle > "$SFR/other"
printf 'n=1; echo "  Failed Api.Cart.Adds [1 ms]"\ngrep -q good lib || { n=2; echo "  Failed Api.Cart.Lib [1 ms]"; }\necho "Total tests: 95"; echo "Failed: $n"; exit 1\n' > "$SFR/t.sh"
sfg add -A; sfg commit -qm base
echo 'shared' > "$SFT/outside"; ln -s ../../outside "$SFT/.claude/project/link"; ln -s nowhere "$SFT/.claude/project/dangling"; ln -s .. "$SFT/.claude/project/loop"
cp "$H/scripts/prover.cjs" "$SFT/.claude/scripts/"; mkdir -p "$SFT/.claude/runs"; echo x > "$SFT/.claude/runs/r"
mkdir -p "$SFT/.claude/worktrees/old"; echo x > "$SFT/.claude/worktrees/old/f"; ln -s ../worktrees "$SFT/.claude/project/wts"; ln -s ../worktrees/old/f "$SFT/.claude/project/wtf"
sfsum() { (cd "$SFR" && find . \( -path ./.git -o -path ./.claude/worktrees \) -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 cksum; git status --porcelain --ignored | grep -v '^!! \.claude/'; ls -A .claude | grep -vx worktrees); }
mkdir -p "$SFR/.claude"; SFSUM=$(sfsum)
sfpv() { SFO=$(node "$SFPV" "$@" 2>/dev/null </dev/null); SFRC=$?; }
sfj() { printf '%s' "$SFO" | node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));console.log(process.argv.slice(1).map((k)=>String(j[k])).join(" "))' "$@" 2>/dev/null; }
sfmut() { printf 'diff --git a/%s b/%s\n--- a/%s\n+++ b/%s\n@@ -1 +1 @@\n-%s\n+bad\n' "$1" "$1" "$1" "$1" "$2" > "$SFT/$1.diff"; }
sfmut lib good; sfmut other idle; SFCMD="node .claude/scripts/test-verdict.cjs --cmd 'bash t.sh'"
for SFC in given default; do
  if [ $SFC = given ]; then SFPV="$H/scripts/prover.cjs"; sfpv open --tree "$SFR" --root "$SFT"; else SFPV="$SFT/.claude/scripts/prover.cjs"; sfpv open --tree "$SFR"; fi
  SFW=$(sfj worktree)
  sfis "prover open, --root $SFC: the root's harness files are in the worktree, nothing else of .claude/" "$(ls -A "$SFW/.claude" 2>/dev/null | paste -sd' ') $(ls -A "$SFW/.claude/hooks" 2>/dev/null)" 'hooks project project.md scripts lib'
  sfpv run --worktree "$SFW" --cmd "$SFCMD"; sfis "prover run, --root $SFC: test-verdict passes on the known failures" "$(sfj exit)" 0
  sfpv try --worktree "$SFW" --patch "$SFT/lib.diff" --cmd "$SFCMD" --timeout 60; sfis "prover try, --root $SFC: a new failure is killed, clean" "$(sfj result exit clean)" 'killed 1 true'
  sfpv try --worktree "$SFW" --patch "$SFT/other.diff" --cmd "$SFCMD" --timeout 60; sfis "prover try, --root $SFC: known failures only is survived, clean" "$(sfj result exit clean)" 'survived 0 true'
  [ $SFC = given ] && { [ -f "$SFW/.claude/project/link" ] && [ ! -L "$SFW/.claude/project/link" ] && [ ! -e "$SFW/.claude/project/loop" ] && [ ! -e "$SFW/.claude/project/wts" ] && [ ! -e "$SFW/.claude/project/wtf" ] && [ -z "$(find "$SFW/.claude" -type l)" ]; } \
    && ok "prover open: a link in the root's files is copied as its content, one into .claude/worktrees or to a folder that holds it is not"
  [ $SFC = given ] && [ -n "$(find "$SFW/.claude" \( -type l -o -name wts -o -name wtf -o -name loop \) 2>/dev/null)$([ -f "$SFW/.claude/project/link" ] || echo x)" ] && fail "prover open: the root's links: in the worktree's project/: $(ls "$SFW/.claude/project" 2>/dev/null | paste -sd' ')"
  sfpv close --worktree "$SFW"; sfis "prover close, --root $SFC" "$(sfj removed)" true
done
# the tree is its own root, as in a plain session: links to the folder the worktree is in, to one above it, and to /
SFPV="$H/scripts/prover.cjs"; SFS="$SFT/own/tree"; mkdir -p "$SFS/.claude/project" "$SFT/own/shared"; git -C "$SFS" init -q; echo '.claude/' > "$SFS/.gitignore"
git -C "$SFS" add -A; git -C "$SFS" -c user.email=hc@local -c user.name=harness-check commit -qm base; echo x > "$SFS/.claude/project.md"; echo n > "$SFS/.claude/project/names"
ln -s "$SFS" "$SFT/own/shared/back"; ln -s "$SFT/own/shared" "$SFS/.claude/project/shared"; ln -s ../worktrees "$SFS/.claude/project/wts"; ln -s / "$SFS/.claude/project/slash"
SFO=$(timeout -s KILL 10 node "$SFPV" open --tree "$SFS" --root "$SFS" 2>/dev/null </dev/null); SFW=$(sfj worktree)
sfis "prover open: links to .claude/worktrees, to / and to a folder above the worktree are left out" "$( (cd "$SFW/.claude/project" 2>/dev/null && find . -mindepth 1 | LC_ALL=C sort | paste -sd' ') )" './names ./shared'
sfpv close --worktree "$SFW"
sfis "the owner's tree is unchanged by open, run, try and close" "$(sfsum)" "$SFSUM"
SFPV="$H/scripts/prover.cjs"; mkdir -p "$SFT/bare/.claude/scripts"
sfpv open --tree "$SFR" --root "$SFT/bare"; SFW=$(sfj worktree); { [ -d "$SFW" ] && [ ! -e "$SFW/.claude" ]; } && ok "prover open: a root without project.md copies nothing" || fail "prover open: a root without project.md: '$SFO', .claude holds '$(ls -A "$SFW/.claude" 2>/dev/null)'"
sfpv close --worktree "$SFW"
sfpv open --tree "$SFR" --root "$SFT/none"; sfis "prover open: a --root that does not exist is exit 2" "$SFRC" 2
printf '!.claude/\n.claude/*\n!.claude/project.md\n!.claude/hooks\n' >> "$SFR/.gitignore"; echo mine > "$SFR/.claude/project.md"; ln -s "$SFT/bare" "$SFR/.claude/hooks"; sfg add -A; sfg commit -qm own
sfpv open --tree "$SFR" --root "$SFT"; SFW=$(sfj worktree); sfis "prover open: the worktree's own project.md stays, the scripts it lacks come from the root" "$(cat "$SFW/.claude/project.md" 2>/dev/null) $(ls "$SFW/.claude/scripts" 2>/dev/null | paste -sd' ')" 'mine prover.cjs test-verdict.cjs'
[ ! -e "$SFT/bare/lib" ] && ok "prover open writes nothing through a linked .claude/hooks" || fail "prover open wrote through the worktree's .claude/hooks link"
sfpv close --worktree "$SFW"
rm -rf "$SFT"

sftext agents/coder.md 'the exit code is the verdict' 'only new failures' 'run the same command once more' '`test_result: pass`' 'flaky' '`RECORDED BUT NOT FAILING`' 'Never edit the names file'
sftext guides/team-contract.md "the Tests command's exit code is the verdict" "A \`.claude/…\` path in a \`project.md\` command is the session root's: call it by absolute path when your source tree has none"
sftext guides/ai-workflow.md '`RECORDED BUT NOT FAILING`' "each test Coder's \`notes\` call flaky"
if [ "$H" = "$ROOT/core" ]; then
  sed -n '/^```json harness$/,/^```$/p' "$ROOT/project-template/project.md" | sed '1d;$d' \
    | node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));process.exit(j.known_failures===null?0:1)' 2>/dev/null \
    && ok "project template: known_failures, null" || fail "project template lacks \"known_failures\": null"
  SFO=$(tr '\n' ' ' < "$ROOT/project-template/project.md" | sed 's/  */ /g')
  for SFC in '- `known_failures`:' 'test-verdict.cjs --cmd' '--partial' 'a little under' 'fewer tests than the margin under `min_total`' 'skipped tests' 'a needed service that is down' 'a stale build' 'same printed name' 'chain any other command outside' "--cmd 'A' && B" 'a second suite inside `--cmd`' 'no test ran' '`RECORDED BUT NOT FAILING`' 'the owner then removes'; do
    case "$SFO" in *"$SFC"*) ok "project template documents '$SFC'" ;; *) fail "project template lacks '$SFC'" ;; esac
  done
  # the worked example, its key and its command, against what `dotnet test` prints with each logger (SDK 10, xUnit):
  # a stub dotnet answers as the logger it is given does, so a sample command without the logger fails here
  SFT=$(mktemp -d); mkdir -p "$SFT/.claude/scripts" "$SFT/.claude/hooks/lib" "$SFT/.claude/project" "$SFT/bin"; cp "$H/scripts/test-verdict.cjs" "$SFT/.claude/scripts/" 2>/dev/null; cp "$H/hooks/lib/review-paths.cjs" "$SFT/.claude/hooks/lib/"
  sfproject "{$(sed -n '/^  ```json$/,/^  ```$/p' "$ROOT/project-template/project.md" | sed '1d;$d')}"; printf 'Api.Cart.Adds\nApi.Cart.Parses(s: "C# 1")\n' > "$SFT/.claude/project/known-failures.txt"
  cat > "$SFT/plain.txt" <<'SFEOF'
  Determining projects to restore...
  All projects are up-to-date for restore.
  Api -> /w/bin/Debug/net10.0/Api.dll
Test run for /w/bin/Debug/net10.0/Api.dll (.NETCoreApp,Version=v10.0)
A total of 1 test files matched the specified pattern.
[xUnit.net 00:00:00.16]     Api.Cart.Adds [FAIL]
[xUnit.net 00:00:00.16]     Api.Cart.Parses(s: "C# 1") [FAIL]
  Failed Api.Cart.Adds [4 ms]
  Error Message:
   Assert.Equal() Failure: Values differ
Expected: 1
Actual:   2
  Stack Trace:
     at Api.Cart.Adds() in /w/CartTests.cs:line 1
  Failed Api.Cart.Parses(s: "C# 1") [1 ms]
  Error Message:
   Assert.Equal() Failure: Strings differ
Expected: "x"
Actual:   "C# 1y"
  Stack Trace:
     at Api.Cart.Parses(String s) in /w/CartTests.cs:line 1

Failed!  - Failed:     2, Passed:  1843, Skipped:     0, Total:  1845, Duration: 23 ms - Api.dll (net10.0)
SFEOF
  { sed '/^Failed!/d; s/^  Failed Api.Cart.Adds /  Passed Api.Cart.Works [2 ms]\n&/' "$SFT/plain.txt"; printf 'Test Run Failed.\nTotal tests: 1845\n     Passed: 1843\n     Failed: 2\n Total time: 0.6279 Seconds\n'; } > "$SFT/normal.txt"
  printf '#!/bin/sh\nf=plain; for a in "$@"; do [ "$a" = "console;verbosity=normal" ] && f=normal; done; cat "%s/$f.txt"; exit 1\n' "$SFT" > "$SFT/bin/dotnet"; chmod +x "$SFT/bin/dotnet"
  SFC=$(grep -oE "node \.claude/scripts/test-verdict\.cjs --cmd 'dotnet test[^']*'" "$ROOT/project-template/project.md" | head -1)
  SFO=$(cd "$SFT" && PATH="$SFT/bin:$PATH" bash -c "${SFC:-echo no dotnet sample command}" 2>&1); sfis "project template: the sample command and key judge a dotnet run" "$? $(printf '%s\n' "$SFO" | tail -1)" '0 verdict: PASS'
  SFO=$(cd "$SFT" && PATH="$SFT/bin:$PATH" node .claude/scripts/test-verdict.cjs --cmd 'dotnet test' 2>&1); SFRC=$?
  case "$SFRC $(printf '%s\n' "$SFO" | tail -1)" in '2 verdict: FAIL ('*'`summary`'*'`total`'*) ok "project template: without the logger the same key gives no verdict, never a pass" ;; *) fail "plain dotnet test output with the template's key: exit $SFRC, '$(printf '%s\n' "$SFO" | tail -1)'" ;; esac
  rm -rf "$SFT"
else
  echo "  SKIP  the template's known_failures (source repo only)"
fi

# ---- part 4 (Task 4): prover.siblings, the sibling repos copied into a private container ----
# g1/project's test reads ../lib-a, whose script reads ../../g2/lib-b: it passes only when both copies are in place
SFT=$(mktemp -d); SFT=$(cd "$SFT" && pwd -P); SFP="$SFT/g1/project"; SFA="$SFT/g1/lib-a"; SFB="$SFT/g2/lib-b"; SFPV="$H/scripts/prover.cjs"; SFWT="$SFP/.claude/worktrees"
sfgi() { git -C "$1" -c user.email=hc@local -c user.name=harness-check -c core.excludesFile=/dev/null "${@:2}"; }   # sfgi <repo> <git arguments>
sfrepo() { mkdir -p "$1"; sfgi "$1" init -q; sfgi "$1" config core.excludesFile /dev/null; sfgi "$1" add -A; sfgi "$1" commit -qm base --allow-empty; }
sfsib() { printf '# facts\n\n```json harness\n{"prover": {"siblings": %s}}\n```\n' "$1" > "$SFP/.claude/project.md"; }   # sfsib <json value>
mkdir -p "$SFP/.claude" "$SFP/inner" "$SFA/sub" "$SFA/obj" "$SFA/swap" "$SFA/nested" "$SFB" "$SFT/g1/plain" "$SFT/out/dir"
printf '.claude/\ninner/\n' > "$SFP/.gitignore"; echo good > "$SFP/lib"; echo idle > "$SFP/other"; echo base > "$SFP/f"; printf '[ "$(sh ../lib-a/y.sh)" = "edited new b" ] && grep -q good lib\n' > "$SFP/t.sh"
printf 'obj/\nnested/\n' > "$SFA/.gitignore"; echo a > "$SFA/y"; echo k > "$SFA/sub/k"; echo s > "$SFA/swap/f"; echo d > "$SFA/deleted"
printf 'cd "$(dirname "$0")" && echo "$(cat y) $(cat new) $(cat ../../g2/lib-b/x)"\n' > "$SFA/y.sh"; echo b > "$SFB/x"
echo keep > "$SFT/out/file"; echo keep > "$SFT/out/dir/f"; ln -s "$SFT/out/file" "$SFA/outfile"; ln -s "$SFT/out/dir" "$SFA/outdir"
for SFC in "$SFP" "$SFP/inner" "$SFA" "$SFA/nested" "$SFB"; do sfrepo "$SFC"; done
# what a working tree can hold: an edit, a deletion, untracked files, ignored output, and a tracked folder that is now a link
echo edited > "$SFA/y"; rm "$SFA/deleted"; echo new > "$SFA/new"; echo bin > "$SFA/obj/bin"; rm -r "$SFA/swap"; ln -s "$SFT/out/dir" "$SFA/swap"; echo linked > "$SFT/out/dir/f"
sfstate() { # every file's sha256 and git status, of the project (its .git aside: a worktree shares it) and, .git included, of the siblings
  (cd "$SFP" && find . \( -path ./.git -o -path ./.claude \) -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum)
  (cd "$SFT" && find g1/lib-a g2/lib-b out -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum; find g1/lib-a g2/lib-b out | LC_ALL=C sort)
  for SFC in "$SFP" "$SFA" "$SFB"; do GIT_OPTIONAL_LOCKS=0 sfgi "$SFC" status --porcelain; done
}
echo owner-edit > "$SFP/f"; mkdir -p "$SFP/.claude/project"; echo n > "$SFP/.claude/project/names"; ln -s ../worktrees "$SFP/.claude/project/wts"
SFSUM=$(sfstate); SFSIBS='["../lib-a", "../../g2/lib-b"]'
sfrefused() { # sfrefused <description> <words of the error> [<open arguments>]: exit 2, and not even .claude/worktrees made
  sfpv open --tree "${3:-$SFP}" --root "$SFP"
  case "$SFRC $(sfj error)" in "2 "*"$2"*) [ ! -e "${3:-$SFP}/.claude/worktrees" ] && ok "prover open refuses $1, nothing written" || fail "prover open refused $1 but wrote .claude/worktrees" ;;
    *) fail "prover open with $1: rc $SFRC, '$SFO'"; rm -rf "$SFWT"; sfgi "$SFP" worktree prune ;; esac
}
sfsib '["../nope"]'; sfrefused "a missing sibling" "does not exist"
sfsib '["../plain"]'; sfrefused "a sibling that is no repo" "not the top of a git repo"
sfsib '["../lib-a/sub"]'; sfrefused "a folder inside a sibling repo" "not the top of a git repo"
sfsib '["inner"]'; sfrefused "a sibling inside the tree" "inside"
sfsib '["."]'; sfrefused "the project itself as a sibling" "inside"
sfgi "$SFT/g1" init -q; sfsib '[".."]'; sfrefused "a sibling that contains the tree" "contains"; rm -rf "$SFT/g1/.git"
sfsib '["../lib-a", "../lib-a/."]'; sfrefused "two entries with one real path" "the same folder"
# the build looks for a copy where the path says, and the copy goes where the real folder is: a link on the way parts the two
ln -s lib-a "$SFT/g1/alias"; ln -s ../g2 "$SFT/g1/g2"; sfsib '["../alias"]'; sfrefused "a sibling that is a link, naming the real path" "$SFA"
sfsib '["../g2/lib-b"]'; sfrefused "a sibling below a linked folder" "$SFB"
sfsib '["../g2/../lib-a"]'; sfrefused "a sibling whose path goes through a link and back" "symbolic link"; rm "$SFT/g1/alias" "$SFT/g1/g2"
sfsib '["../lib-a/nested", "../lib-a"]'; sfrefused "a sibling inside another" "../lib-a/nested"
sfsib '"../lib-a"'; sfrefused "siblings that are no list" "list"
sfsib '["../lib-a", 3]'; sfrefused "a sibling that is no string" "list"
sfsib '["../lib-a"'; sfrefused "a harness block that does not parse" "does not parse"
SFFAR=$(mktemp -d -p /var/tmp 2>/dev/null) && SFFAR=$(cd "$SFFAR" && pwd -P)
if [ -n "$SFFAR" ] && [ "$(printf %s "$SFFAR" | cut -d/ -f2)" != "$(printf %s "$SFT" | cut -d/ -f2)" ]; then
  sfrepo "$SFFAR"; sfsib "[\"$(realpath --relative-to="$SFP" "$SFFAR")\"]"; sfrefused "a sibling that shares only / with the project" "only /"
else echo "  SKIP  a sibling that shares only / (no second top folder to write in)"; fi
[ -n "$SFFAR" ] && rm -rf "$SFFAR"
sfgi "$SFP" worktree add -q --detach "$SFT/co:lon"; sfsib "$SFSIBS"; sfrefused "a tree whose path GIT_CEILING_DIRECTORIES cannot hold" "colon" "$SFT/co:lon"; sfgi "$SFP" worktree remove --force "$SFT/co:lon"
sfgi "$SFP" worktree add -q --detach "$SFT/far/wt"; sfsib '["inner"]'; sfrefused "a sibling inside the root when --tree is elsewhere" "inside" "$SFT/far/wt"
sfsib '["../../far/wt"]'; sfrefused "the tree itself as a sibling" "inside" "$SFT/far/wt"

sfmut4() { printf 'diff --git a/%s b/%s\n--- a/%s\n+++ b/%s\n@@ -1 +1 @@\n-%s\n+bad\n' "$1" "$1" "$1" "$1" "$2" > "$SFT/$1.diff"; }
sfmut4 lib good; sfmut4 other idle; sfsib "$SFSIBS"
sfleft() { ls -A "$1/.claude/worktrees" | grep -v '^\.gitignore$' | paste -sd' '; sfgi "$1" worktree list | grep -F '/prover-'; }   # containers, markers and registrations left in a tree
for SFC in "$SFP" "$SFT/far/wt"; do
  SFN=$([ "$SFC" = "$SFP" ] && echo "the project" || echo "a linked worktree elsewhere")
  sfpv open --tree "$SFC" --root "$SFP"; SFW=$(sfj worktree); SFK="$SFC/.claude/worktrees/prover-$(sfj id)"
  sfis "siblings, --tree $SFN: open returns the worktree at the project's place in the container" "$SFW" "$SFK/g1/project"
  sfis "siblings, --tree $SFN: open reports each copy" "$(printf '%s' "$SFO" | node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));console.log(j.siblings.map((s)=>s.path+" "+s.files+" "+(s.bytes>0)).join("; "),j.ignored)' 2>/dev/null)" "../lib-a 8 true; ../../g2/lib-b 1 true true"
  sfis "siblings, --tree $SFN: a copy is the working tree: edits, untracked files, links; no ignored, deleted or .git" "$(cd "$SFK/g1/lib-a" 2>/dev/null && find . -mindepth 1 | LC_ALL=C sort | paste -sd' '; cat "$SFK/g1/lib-a/y" 2>/dev/null)" "./.gitignore ./new ./outdir ./outfile ./sub ./sub/k ./swap ./y ./y.sh"$'\n'"edited"
  sfis "siblings, --tree $SFN: the root's harness files are in the worktree" "$(ls "$SFW/.claude/project" 2>/dev/null)" names
  [ "$(ls -A "$SFC/.claude/worktrees" 2>/dev/null | grep -c '^\.prover-')" = 0 ] && ok "siblings, --tree $SFN: open leaves no marker" || fail "siblings, --tree $SFN: open left a marker"
  sfpv run --worktree "$SFW" --cmd 'sh t.sh && printf %s "$PROVER_TREE"'; sfis "siblings, --tree $SFN: the tests pass, PROVER_TREE is the tree" "$(sfj exit tail)" "0 $SFC"
  sfpv try --worktree "$SFW" --patch "$SFT/lib.diff" --cmd 'sh t.sh' --timeout 60; sfis "siblings, --tree $SFN: a mutant is killed" "$(sfj result clean)" 'killed true'
  sfpv try --worktree "$SFW" --patch "$SFT/other.diff" --cmd 'sh t.sh' --timeout 60; sfis "siblings, --tree $SFN: a mutant survives" "$(sfj result clean)" 'survived true'
  # git in a copy, or in any folder between the worktree and the tree, must not find the tree above and act on it
  for SFD in ../lib-a ../../g2/lib-b ../.. ../../.. ../../../..; do
    echo owner-edit > "$SFC/f"; sfpv run --worktree "$SFW" --cmd "cd $SFD && git reset -q --hard"
    sfis "siblings, --tree $SFN: git reset --hard in $SFD finds no repo, the owner's edit stays" "$(sfj exit) $(cat "$SFC/f")" '128 owner-edit'
  done
  echo owner-edit > "$SFC/f"; sfpv try --worktree "$SFW" --patch "$SFT/other.diff" --cmd 'git status >/dev/null && ! (cd ../lib-a && git reset -q --hard)' --timeout 60
  sfis "siblings, --tree $SFN: the same under try, where git works in the worktree" "$(sfj result clean) $(cat "$SFC/f")" 'survived true owner-edit'; echo owner-edit > "$SFC/f"
  sfpv run --worktree "$SFW" --cmd 'git status --porcelain >/dev/null && cd .claude && git rev-parse --show-toplevel'; sfis "siblings, --tree $SFN: git works in the worktree and its folders" "$(sfj exit tail)" "0 $SFW"
  export GIT_CEILING_DIRECTORIES=/zz; sfpv run --worktree "$SFW" --cmd 'printf %s "$GIT_CEILING_DIRECTORIES"'; unset GIT_CEILING_DIRECTORIES
  sfis "siblings, --tree $SFN: GIT_CEILING_DIRECTORIES is .claude/, the tree, then the caller's value" "$(sfj tail)" "$SFC/.claude:$SFC:/zz"
  if [ "$SFC" = "$SFP" ]; then
    sfgi "$SFP" worktree add -q --detach "$SFK/g1/hand"; SFN2=
    for SFD in "$SFK" "$SFK/g1" "$SFK/g1/lib-a" "$SFW/.claude" "$SFK/g1/hand"; do sfpv close --worktree "$SFD"; SFN2="$SFN2$SFRC"; done
    sfis "close refuses a container's folders that are not the recorded worktree, a hand-made worktree included" "$SFN2 $([ -f "$SFW/lib" ] && [ -f "$SFK/g1/hand/lib" ] && [ -f "$SFK/g1/lib-a/y" ] && echo kept)" '22222 kept'
    sfgi "$SFP" worktree lock "$SFK/g1/hand"; sfpv close --worktree "$SFW"
    sfis "close leaves a container that holds a locked worktree" "$(sfj removed) $([ -f "$SFW/lib" ] && [ -f "$SFK/g1/hand/lib" ] && [ -f "$SFK/g1/lib-a/y" ] && echo kept)" 'false kept'
    sfgi "$SFP" worktree unlock "$SFK/g1/hand" 2>/dev/null; sfgi "$SFP" worktree remove --force "$SFK/g1/hand" 2>/dev/null
  fi
  sfpv close --worktree "$SFW"; sfis "siblings, --tree $SFN: close removes the container, the marker and the registration" "$(sfj removed) $(sfleft "$SFC")" 'true '
done
sfgi "$SFP" worktree remove --force "$SFT/far/wt" 2>/dev/null
sfis "the project and both siblings are byte for byte as before, and so is what the copied links point at" "$(sfstate | cksum)" "$(printf '%s\n' "$SFSUM" | cksum)"

ln -s "$SFT/g1" "$SFT/via"; sfpv open --tree "$SFT/via/project" --root "$SFT/via/project"; SFW=$(sfj worktree)
sfpv run --worktree "$SFW" --cmd 'sh t.sh'; sfis "siblings: a root and tree reached through a link work" "$(sfj exit)" 0; sfpv close --worktree "$SFW"; rm "$SFT/via"

# crashes. A git that kills the prover at a named call; its owner lives, until sfdead rewrites the marker
mkdir -p "$SFT/bin"; printf '#!/bin/sh\ncase " $* " in *" $SFKILL "*) [ -z "$SFLATE" ] || "%s" "$@"; kill -KILL $PPID; exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v git)" "$(command -v git)" > "$SFT/bin/git"; chmod +x "$SFT/bin/git"
sfcrash() { (export PATH="$SFT/bin:$PATH" SFKILL="$1" SFLATE="${2:-}"; node "$SFPV" "${@:3}" >/dev/null 2>&1 </dev/null) 2>/dev/null; }   # sfcrash <git call> <1: after it ran> <subcommand…>
sfcont() { ls "$SFWT" | grep '^prover-' | head -1; }
SFDEADPID=$(sh -c 'echo $$')
sfdead() { sed -i "s/\"pid\":[0-9]*/\"pid\":$SFDEADPID/" "$SFWT/.$1.json" 2>/dev/null; }   # sfdead <prover-id>: its marker's owner is gone
sfnext() { sfpv open --tree "$SFP" --root "$SFP"; SFKEPT=$(printf '%s' "$SFO" | node -e 'const j=JSON.parse(require("fs").readFileSync(0,"utf8"));console.log(j.stale_kept?j.stale_kept.map((k)=>k.worktree+": "+k.reason).join("; "):"none")' 2>/dev/null); SFW=$(sfj worktree); sfpv close --worktree "$SFW"; }   # the next open, closed again
for SFC in 'write-tree' 'worktree add'; do
  sfcrash "$SFC" "" open --tree "$SFP" --root "$SFP"; SFK=$(sfcont)
  { [ -n "$SFK" ] && [ -f "$SFWT/$SFK/g1/lib-a/y" ] && [ -f "$SFWT/.$SFK.json" ]; } && ok "open killed at git $SFC: the copies and the marker are there" || fail "open killed at git $SFC: container '$SFK', left '$(sfleft "$SFP")'"
  sfnext; [ -n "$SFK" ] && [ -f "$SFWT/$SFK/g1/lib-a/y" ] && [ -f "$SFWT/.$SFK.json" ] && ok "open killed at git $SFC: kept while its owner lives" || fail "open killed at git $SFC: removed while its owner lives"
  if [ "$SFC" = write-tree ]; then
    sfgi "$SFP" worktree lock "$SFWT/$SFK/g1/project"; sfdead "$SFK"; sfnext
    [ -f "$SFWT/$SFK/g1/project/lib" ] && [ -f "$SFWT/$SFK/g1/lib-a/y" ] && ok "a dead open's container that holds a locked worktree stays" || fail "the sweep removed a container that holds a locked worktree"
    case "$SFKEPT" in "$SFWT/$SFK: "*locked*) ok "open reports the locked dead container in stale_kept" ;; *) fail "open does not report the locked dead container: '$SFKEPT'" ;; esac
    sfgi "$SFP" worktree unlock "$SFWT/$SFK/g1/project" 2>/dev/null
  fi
  sfdead "$SFK"; sfnext; sfis "open killed at git $SFC: the next open removes the container once its owner is gone" "$(sfleft "$SFP")" ''
done
sfpv open --tree "$SFP" --root "$SFP"; SFW=$(sfj worktree); sfcrash 'worktree remove' 1 close --worktree "$SFW"; SFK=$(sfcont)
[ -n "$SFK" ] && [ ! -e "$SFW" ] && [ -d "$SFWT/$SFK/g1/lib-a" ] && ok "close killed after git removed the worktree: the container is still there" || fail "close killed midway: '$(sfleft "$SFP")'"
sfnext; sfis "close killed midway: the next open removes what it left" "$(sfleft "$SFP")" ''
# only a marker: the container empty (killed before its stamp), or a folder someone else made under that name
for SFC in empty half foreign unmarked; do
  sfcrash 'worktree add' "" open --tree "$SFP" --root "$SFP"; SFK=$(sfcont); sfdead "$SFK"; [ -n "$SFK" ] || SFK=prover-none
  rm -rf "${SFWT:?}/$SFK"; mkdir -p "$SFWT/$SFK"; case $SFC in empty) ;; half) echo 12 > "$SFWT/$SFK/.prover-stamp.tmp" ;; *) echo mine > "$SFWT/$SFK/n.txt" ;; esac; [ $SFC != unmarked ] || rm -f "$SFWT/.$SFK.json"
  sfnext; case $SFC in
    empty|half) [ "$SFK" != prover-none ] && [ ! -e "$SFWT/$SFK" ] && ok "a dead open's container with no finished stamp goes ($SFC)" || fail "a dead open's container with no finished stamp stays ($SFC)" ;;
    *) [ "$SFK" != prover-none ] && [ -f "$SFWT/$SFK/n.txt" ] && ok "a folder this script did not make stays ($SFC)" || fail "the sweep removed a folder this script did not make ($SFC)" ;; esac
  rm -rf "${SFWT:?}/$SFK" "$SFWT/.$SFK.json"
done
# a container whose session is gone after open finished: judged by the record alone
sfgone() { node -e 'require("child_process").spawnSync("node",process.argv.slice(1))' "$SFPV" open --tree "$SFP" --root "$SFP"; SFK=$(sfcont); }   # an open whose session ends at once
sfgone
[ -n "$SFK" ] && [ ! -e "$SFWT/.$SFK.json" ] && [ -f "$SFWT/$SFK/g1/project/lib" ] || fail "an open in a session that ended: '$(sfleft "$SFP")'"
sfnext; [ -n "$SFK" ] && [ -z "$(sfleft "$SFP")" ] && ok "a recorded container goes once its session is gone" || fail "a dead session's container stays: '$(sfleft "$SFP")'"
# what the sweep cannot delete is reported, does not stop open, and a container is tried again
if [ "$(id -u)" != 0 ]; then
  sfgone; chmod 555 "$SFWT/$SFK/g1/lib-a/sub"; sfnext
  case "$SFKEPT" in "$SFWT/$SFK: "*EACCES*) ok "open reports a dead container it cannot delete in stale_kept" ;; *) fail "open does not report a dead container it cannot delete: '$SFKEPT'" ;; esac
  chmod 755 "$SFWT/$SFK/g1/lib-a/sub" 2>/dev/null; sfnext; sfis "the next open deletes it, and then has no stale_kept" "$(sfleft "$SFP") $SFKEPT" ' none'
  sfsib null; sfgone; mkdir "$SFWT/$SFK/ro"; echo x > "$SFWT/$SFK/ro/x"; chmod 555 "$SFWT/$SFK/ro"; sfnext
  case "$SFRC $SFKEPT" in "0 $SFWT/$SFK: "*EACCES*) ok "open reports a dead worktree it cannot delete in stale_kept" ;; *) fail "open does not report a dead worktree it cannot delete: rc $SFRC, '$SFKEPT'" ;; esac
  chmod 755 "$SFWT/$SFK/ro" 2>/dev/null; rm -rf "${SFWT:?}/$SFK"; sfgi "$SFP" worktree prune
fi
sfsib null; sfgone; sfgi "$SFP" worktree lock "$SFWT/$SFK"; sfnext
case "$([ -f "$SFWT/$SFK/lib" ] && echo kept) $SFKEPT" in "kept $SFWT/$SFK: "*locked*) ok "open keeps and reports a dead, locked worktree" ;; *) fail "a dead, locked worktree: '$SFKEPT'" ;; esac
sfgi "$SFP" worktree unlock "$SFWT/$SFK"; sfgi "$SFP" worktree remove --force "$SFWT/$SFK"; sfsib "$SFSIBS"
# a sibling that cannot be copied: open reports the error and leaves nothing
if [ "$(id -u)" != 0 ]; then
  chmod 000 "$SFB/x"; sfpv open --tree "$SFP" --root "$SFP"; chmod 644 "$SFB/x"
  case "$(sfj error)" in "open failed, worktree removed"*) sfis "a copy that fails: open removes the container" "$(sfleft "$SFP")" '' ;; *) fail "a sibling that cannot be read: '$SFO'" ;; esac
fi
sfis "the crashes and refusals left the project and the siblings unchanged" "$(sfstate | cksum)" "$(printf '%s\n' "$SFSUM" | cksum)"
for SFC in null '[]'; do
  sfsib "$SFC"; sfpv open --tree "$SFP" --root "$SFP"; SFW=$(sfj worktree)
  sfis "siblings $SFC: the container is the worktree, and open's reply has no new key" "$SFW $(printf '%s' "$SFO" | node -e 'console.log(Object.keys(JSON.parse(require("fs").readFileSync(0,"utf8"))).join(" "))' 2>/dev/null)" "$SFWT/prover-$(sfj id) worktree id ignored stale_removed"
  sfpv run --worktree "$SFW" --cmd 'printf %s "$PROVER_TREE"'; sfis "siblings $SFC: PROVER_TREE is the tree" "$(sfj tail)" "$SFP"
  sfpv run --worktree "$SFW" --cmd 'printf %s "${GIT_CEILING_DIRECTORIES-unset}"'; sfis "siblings $SFC: GIT_CEILING_DIRECTORIES is .claude/ and the tree" "$(sfj tail)" "$SFP/.claude:$SFP"
  # the worktree lies three folders below the tree: git run above it must not reach the owner's repo either
  for SFD in .. ../..; do
    echo owner-edit > "$SFP/f"; sfpv run --worktree "$SFW" --cmd "cd $SFD && git reset -q --hard"
    sfis "siblings $SFC: git reset --hard in $SFD finds no repo, the owner's edit stays" "$(sfj exit) $(cat "$SFP/f")" '128 owner-edit'
  done; echo owner-edit > "$SFP/f"
  sfpv run --worktree "$SFW" --cmd 'git rev-parse --show-toplevel; git -C "$PROVER_TREE" rev-parse --show-toplevel; mkdir -p s && git -C s rev-parse --show-toplevel'
  sfis "siblings $SFC: git finds the worktree from it and its folders, and the tree from the tree itself" "$(sfj exit tail)" "0 $SFW"$'\n'"$SFP"$'\n'"$SFW"
  sfpv close --worktree "$SFW"; sfis "siblings $SFC: close" "$(sfj removed) $(sfleft "$SFP")" 'true '
done
# .claude/ can be a git repo of its own: git run below it must not act on that one either. From .claude/ itself git finds
# it, as no ceiling applies to the folder git starts in: pinned with rev-parse, so that the header's limit stays true
sfrepo "$SFP/.claude"
for SFC in null "$SFSIBS"; do
  sfsib "$SFC"; sfpv open --tree "$SFP" --root "$SFP"; SFW=$(sfj worktree)
  if [ "$SFC" = null ]; then SFN="no siblings"; SFDS=".."; SFD2=../..; else SFN="siblings"; SFDS="../lib-a ../../g2/lib-b .. ../.. ../../.."; SFD2=../../../..; fi
  for SFD in $SFDS; do
    echo owner-edit > "$SFP/.claude/project/names"; sfpv run --worktree "$SFW" --cmd "cd $SFD && git reset -q --hard"
    sfis ".claude/ is a repo, $SFN: git reset --hard in $SFD finds no repo, the edit in .claude/ stays" "$(sfj exit) $(cat "$SFP/.claude/project/names")" '128 owner-edit'
    sfsib "$SFC"   # a reset that got through took project.md back too
  done
  sfpv run --worktree "$SFW" --cmd "git status --porcelain >/dev/null && git rev-parse --show-toplevel && git -C .claude rev-parse --show-toplevel && git -C $SFD2 rev-parse --show-toplevel"
  sfis ".claude/ is a repo, $SFN: git works in the worktree; from .claude/ itself it finds that repo" "$(sfj exit tail)" "0 $SFW"$'\n'"$SFW"$'\n'"$SFP/.claude"
  sfpv close --worktree "$SFW"
done
# a colon splits the ceiling list, so such a tree cannot be named in it: without siblings the prover works as before
sfsib null; sfgi "$SFP" worktree add -q --detach "$SFT/co:lon"; sfpv open --tree "$SFT/co:lon" --root "$SFP"; SFW=$(sfj worktree)
sfpv run --worktree "$SFW" --cmd 'printf %s "${GIT_CEILING_DIRECTORIES-unset}"'; SFN=$(sfj exit tail)
export GIT_CEILING_DIRECTORIES=/zz; sfpv run --worktree "$SFW" --cmd 'printf %s "$GIT_CEILING_DIRECTORIES"'; unset GIT_CEILING_DIRECTORIES
sfis "no siblings, a tree path with a colon: not refused, GIT_CEILING_DIRECTORIES as the caller had it" "$SFN, $(sfj exit tail)" '0 unset, 0 /zz'
sfpv close --worktree "$SFW"; sfgi "$SFP" worktree remove --force "$SFT/co:lon"
chmod -R u+w "$SFT"; rm -rf "$SFT"
if [ "$H" = "$ROOT/core" ]; then
  SFO=$(tr '\n' ' ' < "$ROOT/project-template/project.md" | sed 's/  */ /g')
  for SFC in '"siblings": ["../lib-a", "../../group/lib-b"]' "siblings' own siblings" '`$PROVER_TREE` in place of `../../..`' 'searches upward' 'git in a copy finds no repo' 'from a folder below it, no repo' 'through a symbolic link' 'holds a colon' 'is not undone between mutants'; do
    case "$SFO" in *"$SFC"*) ok "project template documents '$SFC'" ;; *) fail "project template lacks '$SFC'" ;; esac
  done
else
  echo "  SKIP  the template's prover.siblings (source repo only)"
fi
if [ "$H" = "$ROOT/core" ]; then   # a project with no dev server is told where to go from the section it leaves empty
  SFO=$(sed -n '/^## Dev server/,/^## Branches/p' "$ROOT/project-template/project.md" | tr '\n' ' ' | sed 's/  */ /g')
  for SFC in 'the test suite is the surface' 'testing guide' '`Surface`' '`Red run: test`' 'guides/harness-maintenance.md'; do
    case "$SFO" in *"$SFC"*) ok "project template § Dev server: '$SFC'" ;; *) fail "project template § Dev server lacks '$SFC'" ;; esac
  done
else
  echo "  SKIP  the template's § Dev server (source repo only)"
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

# ---- part 1 (Task 5): the red run of /fix-bug can be a new failing test ----
# Instructions for agents: each rule is looked for in the section its reader acts from, so a rule that moves
# out of that reader's sight fails here too.
sfsec() { # sfsec <file under $H> <first line, ERE> <line after the last, ERE; "" = to the end>: that section on one line
  SFS="$2" SFE="$3" awk 'BEGIN { s = ENVIRON["SFS"]; e = ENVIRON["SFE"] }   # not -v, which eats the backslashes
    !f && $0 ~ s { f = 1; print; next } f && e != "" && $0 ~ e { exit } f' "$H/$1" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g'
}
sfhas() { # sfhas <where> <text> <token...>
  local w="$1" s="$2" t; shift 2
  for t in "$@"; do case "$s" in *"$t"*) ok "$w: '$t'" ;; *) fail "$w lacks '$t'" ;; esac; done
}
sfnot() { # sfnot <where> <text> <token...>: an empty text is a lost section, not a clean one
  local w="$1" s="$2" t; shift 2
  [ -n "$s" ] || { fail "$w: section not found"; return; }
  for t in "$@"; do case "$s" in *"$t"*) fail "$w still has '$t'" ;; *) ok "$w has no '$t'" ;; esac; done
}
sforder() { # sforder <where> <text> <token...>: each token comes after the one before it
  local w="$1" s="$2" t; shift 2
  for t in "$@"; do case "$s" in *"$t"*) s=${s#*"$t"} ;; *) fail "$w: '$t' is missing or out of order"; return ;; esac; done
  ok "$w: in order"
}
SFW=guides/ai-workflow.md
SFO=$(sfsec $SFW '^state:' '^```')
sfhas "state block" "$SFO" 'red_snapshot: {dir: .claude/runs/<run slug>-red, base: <sha' 'red_test_fix: no | yes' 'red_sent_back: no | yes' 'red_files: [{path: <path>, sha256: <sum>}]'

# a run with no such scenario reads what it read before: the switch is one line, and B5, B6 and the branch gate carry no condition
SFO=$(sfsec $SFW '^\*\*B5\. Spec review\*\* and ' '^\*\*B5\. Spec review\.\*\*')
sfhas "B5/B6 switch" "$SFO" '**B5. Spec review** and **B6. Red** go out in one message.' 'when `repro: pending` and a `repro: yes` scenario'"'"'s surface has `Red run: test`' '§ The red test'
SFO=$(sfsec $SFW '^\*\*B5\. Spec review\.\*\*' '^\*\*B7\. Fix')
sfnot "B5, B6 and the branch gate" "$SFO" '`Red run' 'RED TEST' 'red_snapshot' 'red_test_fix' 'fault:'
sfhas "branch gate" "$SFO" 'In bug mode the branch gate runs after Red, not at the start' '§ The red test'
SFO=$(sfsec $SFW '^\*\*B2\. ' '^\*\*B3\. ')
sfhas "B2" "$SFO" '`Red run: test`' 'is not a question for the owner: it stays `repro: pending`'
SFO=$(sfsec $SFW '^\*\*B4\. ' '^\*\*B5\. ')
sfhas "B4" "$SFO" 'Coder is never resumed while `repro: pending`, with one exception: `RED TEST`'
SFO=$(sfsec $SFW '^\*\*B7\. Fix' '^### ')
sfhas "B7" "$SFO" '`red_files`' '§ The red test'

SFO=$(sfsec $SFW '^### The red test' '^## ')
sforder "§ The red test: spec review, gate, snapshot, Coder, check, Tester, sums" "$SFO" 'the spec review, goes out alone' '**Branch gate**' '**B6a. Write the test.**' \
  ' snapshot "$BASE" "$D"' 'tree-delta.sh "$BASE" "$D"' 'RED TEST: write the tests the repro scenarios name, and any other new test the spec puts in the same files; no fix' '**The check**' 'Only then B6b' '**B6b. Red check.**' '**Seen red.**' '`red_files`'
sfhas "§ The red test, who is on it" "$SFO" 'no column or an empty cell means `drive`' 'while `repro: pending`' '`--no-test`' 'again after every spec fix' 'Any other value stops the run: final `BLOCKED` naming the row'
sfhas "§ The red test, B6a" "$SFO" 'Taken once per run' 'Exit 2, or `# no snapshot` as the first line' 'never read as "only tests changed"' 'the spec has been reviewed: read its `repro: yes` scenarios again' 'A `code` line with `red_sent_back: no`' 'leave a helper, fixture or test-project file the test needs' \
  'or Coder'"'"'s `BLOCKED` with a blocker that starts `test file:`' 'add its folder to `test_paths` in `project.md` and `--resume`' \
  'for a file a build rewrites, to list it in `generated_paths`' 'A `doc` line is allowed' 'no test was written or changed' 'Coder revises the test already in the tree'
sfhas "§ The red test, a missing seam" "$SFO" '`seam:`' 'name another seam that exists' 'or waive the repro' 'Allowing the new seam is not a choice' 'Under `--auto`: final `NEEDS_OWNER`'
sfhas "§ The red test, B6b" "$SFO" 'run and failed with' 'never red' '`repro_results[]` before the status' 'only the repro tests decide red'
sfhas "§ The red test, not red" "$SFO" '| `not_executable`, `fault: test`' '`red_test_fix: yes`' '| `not_executable`, `fault: scenario`' '`red_refix: yes`' 'then B6a and B6b again' \
  '| `not_reproduced`' 'widen, proceed or stop' 'counts as `not_reproduced`' 'final `NOT_REPRODUCED`' \
  '| `BUGS_FOUND`: a failure of the run, never a `fault`' 'no `red_*` field changes' '`--resume` runs B6b again'
sfhas "§ The red test, seen red" "$SFO" 'For every `test` path the last check listed' 'the file of every test the `repro: yes` scenarios name' '`red_tests[].path`' 'was in the tree before the snapshot' 'in one write'
sfnot "§ The red test, seen red" "$SFO" 'every path the last check listed'
sfhas "§ The red test, proceeding without red" "$SFO" 'whether to keep the unproven test' 'never seen red'
sfhas "§ The red test, the test stays" "$SFO" 'before each Tester resume and before the final block' 'accepts the changed test or has the edit undone' 'Under `--auto` a difference ends the run: final `NEEDS_OWNER`' 'No agent re-proves it red' 'a decision covers one edit' 'complete before it is frozen' 'the tests that go in other files' '`.claude/runs/<run-slug>-evidence/red-files/<path>`'

SFO=$(sfsec $SFW '^### Resume' '^## ')
sfhas "§ Resume" "$SFO" 'with a `test` line in the delta, go to B6b' 'otherwise start B6a' 'the spec review is not repeated' 'from `coding` on, and at `red` in a red-test run' 'with `repro` settled' 'run B6a'"'"'s check, then complete `red_files`'
SFO=$(sfsec $SFW '^## Tool boundaries' '^## Verification')
sfhas "§ Tool boundaries" "$SFO" 'the commands its testing guide names' '`rm` of an untracked file Coder created' '`cp` from `red-files/`'

# the lead's commands, as the guide prints them, on a source tree with an empty diff
SFT=$(mktemp -d); SFT=$(cd "$SFT" && pwd -P); mkdir -p "$SFT/s/.claude/runs" "$SFT/w/tests" "$SFT/w/src"; cp -r "$H/scripts" "$H/hooks" "$SFT/s/.claude/"
printf 'a\n' > "$SFT/w/src/a.ts"
(cd "$SFT/w" && git init -q && git config core.excludesFile /dev/null && git add -A && git -c user.email=hc@local -c user.name=harness-check commit -qm base)
SFO=$(awk '/^### The red test/{f=1} /^## /&&f{exit} f' "$H/$SFW" | sed -n '/```bash/,/```/p' | grep -v '```' | sed "s|<source tree>|$SFT/w|g; s|<session root>|$SFT/s|g; s|<run slug>|2026-01-01-x|g")
sfred() { bash -c "$(printf '%s\n' "$SFO" | grep -E "$1")" 2>/dev/null; }   # sfred <the lines to run>
if [ -n "$SFO" ]; then
  sfred '^ *(BASE|D)=|snapshot'; [ -f "$SFT/s/.claude/runs/2026-01-01-x-red/diff.patch" ] && ok "red test: the guide's snapshot command works on an empty diff" || fail "red test: the guide's snapshot command writes no snapshot"
  printf 't\n' > "$SFT/w/tests/red.ts"; sfis "red test: the guide's check lists the new test, and nothing else" "$(sfred '^ *(BASE|D)=|tree-delta')" $'test\ttests/red.ts'
  printf 'b\n' >> "$SFT/w/src/a.ts"; sfis "red test: the guide's check names code Coder touched" "$(sfred '^ *(BASE|D)=|tree-delta')" $'code\tsrc/a.ts\ntest\ttests/red.ts'
  # a helper in a folder the harness does not know: refused, then a test once the owner sets test_paths, on the same snapshot
  printf 'a\n' > "$SFT/w/src/a.ts"; mkdir -p "$SFT/w/Api.UnitTests"; printf 'h\n' > "$SFT/w/Api.UnitTests/Builder.cs"
  sfis "red test: a helper in an unknown test folder is code without test_paths" "$(sfred '^ *(BASE|D)=|tree-delta')" $'code\tApi.UnitTests/Builder.cs\ntest\ttests/red.ts'
  printf '```json harness\n{"test_paths": ["Api.UnitTests/**"]}\n```\n' > "$SFT/s/.claude/project.md"
  sfis "red test: with test_paths the same check passes on --resume" "$(sfred '^ *(BASE|D)=|tree-delta')" $'test\tApi.UnitTests/Builder.cs\ntest\ttests/red.ts'
  rm -rf "$SFT/s/.claude/runs/2026-01-01-x-red"; sfis "red test: a lost snapshot says so on the first line" "$(sfred '^ *(BASE|D)=|tree-delta' | head -1)" '# no snapshot'
else fail "§ The red test prints no commands for the snapshot and the check"; fi
rm -rf "$SFT"

SFO=$(sfsec commands/fix-bug.md '^- \*\*Spec review and red' '^- \*\*Branch gate')
sfhas "fix-bug § Where, spec review and red" "$SFO" 'Do not resume Coder until both are back' '`Red run: test`' '§ The red test'
SFO=$(sfsec commands/fix-bug.md '^- \*\*Branch gate' '^- \*\*Every later')
sfhas "fix-bug § Where, branch gate" "$SFO" 'after the red run' 'before the red test is written'
SFO=$(sfsec commands/fix-bug.md '^## What you do NOT do' '')
sfhas "fix-bug § What you do NOT do" "$SFO" 'Never resume Coder before the spec review and the red run are both back, with one exception' 'before the red test is written'

SFO=$(sfsec agents/coder.md '^### Red test' '^### |^\*\*A blocking')
sfhas "coder.md § Red test" "$SFO" '`RED TEST`' 'any other new test the spec puts in the same files' 'needs code the fix adds' 'List only the tests the scenarios name' 'no fix' '`red_tests`' '`test_result: red`' 'never bend the test' '`BLOCKED`' '`seam:`' 'Do not edit a file in `red_files`' 'blocking `QUESTION`' 'your own change' 'product code' 'leave a helper, fixture or test-project file the test needs' '`test file:`' 'a test that already existed'
SFO=$(sfsec agents/coder.md '^2\. \*\*Read' '^3\. ')
sfhas "coder.md step 2" "$SFO" '"the spec is final" message carries `repro: <state>`'
SFO=$(sfsec agents/coder.md '^## Output' '')
sfhas "coder.md § Output" "$SFO" 'test_result: pass | fail | n/a | red' 'red_tests:'
SFO=$(sfsec agents/coder.md '^## Bash whitelist' '^## Team')
sfhas "coder.md § Bash whitelist" "$SFO" '`RED TEST`' 'testing guide'
SFO=$(sfsec agents/coder.md '^\*\*Standby in bug mode' '^### ')
sfhas "coder.md, standby" "$SFO" '`RED TEST`' 'the spec is final'

SFO=$(sfsec agents/tester.md '^### Red check' '^\*\*Bug or decision')
sfhas "tester.md § Red check" "$SFO" 'does not compile, was skipped or is missing' '`not_executable`, never `reproduced`' '`fault: test`' '`fault: scenario`' 'run and failed with' 'before any fix' 'a failure of the run, never a `fault`'
sfnot "tester.md § Red check" "$SFO" 'before Coder has touched anything'
SFO=$(sfsec agents/tester.md '^2\. \*\*' '^3\. \*\*')
sfhas "tester.md step 2" "$SFO" 'Only a surface that has a dev server'
SFO=$(sfsec agents/tester.md '^3\. \*\*' '^4\. \*\*')
sfhas "tester.md step 3" "$SFO" 'test suite' 'is `fail`, never `pass`'
SFO=$(sfsec agents/tester.md '^## What you do NOT do' '^## Output')
sfhas "tester.md § What you do NOT do" "$SFO" 'commands your testing guide names'
SFO=$(sfsec agents/tester.md '^## Output' '')
sfhas "tester.md § Output" "$SFO" 'fault: test | scenario' 'on a test suite also BUGS_FOUND'

SFO=$(sfsec agents/planner.md '^1\. \*\*Detect' '^2\. ')
sfhas "planner.md, a bug spec" "$SFO" '`Red run: test`' 'the tests to be written' 'the failure message' 'may share their files' 'needs code the fix adds'
SFO=$(sfsec agents/planner.md '^4\. \*\*Write' '^5\. ')
sfhas "planner.md step 4" "$SFO" 'In a bug spec' '`stands for: <that surface>`' 'covers the affected code'
SFO=$(sfsec agents/incident-investigator.md '^7\. \*\*Repro' '^8\. ')
sfhas "incident-investigator.md step 7" "$SFO" '`Red run: test`' 'dispatch no `repro-driver`' '`repro: not_run`' 'seam' 'observation' 'the one the user was on when it has a testing guide' '`stands for: <that surface>`' 'covers the affected code'
SFO=$(sfsec guides/harness-maintenance.md '^- \*\*Surfaces' '^- \*\*harness-check')
sfhas "harness-maintenance.md, Surfaces" "$SFO" '`Red run`' '`drive`' '`test`' 'an index without either column stays valid' 'stands for' 'Any other value stops the run'
SFO=$(sfsec guides/team-contract.md '^### Per-agent' '^## ')
sfhas "team-contract.md, payloads" "$SFO" '`test_result: pass\|fail\|n/a\|red`' '`red_tests[]`' '`fault: test \| scenario`' 'a failure of the run, never a `fault`'
SFO=$(sfsec guides/team-contract.md '^## Unit tests' '^## Message')
sfhas "team-contract.md § Unit tests" "$SFO" 'exercises each scenario on its surface, as the testing guide says: the running app, or the test suite where that is the project'"'"'s surface' "Coder's own test run never replaces"
sfnot "team-contract.md § Unit tests" "$SFO" 'only drives the running app'
SFO=$(sfsec rules/bug-fixes.md '^## What this means' '^## Mimic')
sfhas "bug-fixes.md" "$SFO" 'failing test'
SFO=$(sfsec rules/verification.md '^# Verification' '^## ')
sfhas "verification.md" "$SFO" 'the running app, or the test suite where that is the project'"'"'s surface'
SFO=$(sfsec templates/spec-template.md '^## Test Scenarios' '^## Open')
sfhas "spec-template.md" "$SFO" '`Red run: test`' 'the failure message' 'may share their files' '`stands for: <that surface>`'
for SFC in CLAUDE.md rules/plugin-skills.md; do sftext "$SFC" 'exercise the running app, or the suite where that is the surface'; done
# one spelling of each shared name, wherever it is written
for SFC in guides/ai-workflow.md guides/team-contract.md agents/tester.md; do sftext "$SFC" 'fault: test'; done
for SFC in guides/ai-workflow.md guides/team-contract.md agents/coder.md; do sftext "$SFC" 'RED TEST' 'red_tests'; done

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

# ---- settings-check.cjs: a wrong value in project.md shows before a review does (2026-12-23) ----
# An install with one sibling, whose settings each case replaces. The rules of generated_paths, known_failures and
# prover.siblings are their own scripts' (asked, not copied), so one refused value of each proves the wiring.
SFT=$(mktemp -d); SFT=$(cd "$SFT" && pwd -P); SFP="$SFT/project"; mkdir -p "$SFP/.claude/scripts" "$SFP/.claude/hooks/lib" "$SFP/.claude/project" "$SFP/.claude/rules/project" "$SFP/docs" "$SFT/lib-a"
mkdir "$SFP/.claude/guides"; cp "$H/guides/thoroughness.md" "$SFP/.claude/guides/"; cp "$H"/scripts/*.cjs "$H"/scripts/*.sh "$SFP/.claude/scripts/" 2>/dev/null; cp "$H"/hooks/lib/*.cjs "$SFP/.claude/hooks/lib/"
for d in "$SFP" "$SFT/lib-a"; do git -C "$d" init -q; done; echo x > "$SFP/docs/api.xml"; git -C "$SFP" add docs; echo t.known > "$SFP/.claude/project/known.txt"
SFKF='"known_failures":{"file":".claude/project/known.txt","failed":"^F (.+)$","summary":"^Failed: (\\d+)","total":"^Total: (\\d+)","min_total":9,"broken":"error"}'
sfset() { # sfset <json members> [Tests command]: writes project.md, runs the check: SFO its output, SFRC its exit code
  printf '# facts\n\n```json harness\n{%s}\n```\n\n| Tests | `%s` | x | no |\n' "$1" "${2:-node .claude/scripts/test-verdict.cjs --cmd t}" > "$SFP/.claude/project.md"
  SFO=$(node "$SFP/.claude/scripts/settings-check.cjs" 2>&1); SFRC=$?; }
sfgood() { sfset "$2" "${3:-}"; { [ "$SFRC" = 0 ] && ! printf '%s\n' "$SFO" | grep -qE 'FAIL|WARN'; } && ok "settings-check: $1 → nothing to say" || fail "settings-check: $1: rc $SFRC, '$(printf '%s' "$SFO" | head -c 300)'"; }
sfbad() { # sfbad <description> <json members> <text the FAIL line holds>
  sfset "$2"; { [ "$SFRC" = 1 ] && printf '%s\n' "$SFO" | grep -E '^  FAIL  settings: ' | grep -qF -- "$3"; } && ok "settings-check: $1 → FAIL" || fail "settings-check: $1: rc $SFRC, '$(printf '%s' "$SFO" | head -c 300)' (want '$3')"; }
sfwarn() { # sfwarn <description> <json members> <text> [Tests command]: said, but the exit code stays 0
  sfset "$2" "${4:-}"; { [ "$SFRC" = 0 ] && printf '%s\n' "$SFO" | grep -E '^  WARN  settings: ' | grep -qF -- "$3"; } && ok "settings-check: $1 → WARN" || fail "settings-check: $1: rc $SFRC, '$(printf '%s' "$SFO" | head -c 300)' (want '$3')"; }
sfgood "every key right" '"shared_branches":["main","release/*"],"test_runner_marker":"","dev_ports":[3000],"measurement_lock":"x.md","heavy_commands":["\\bmake\\b"],"lint_on_request_only":true,"thoroughness":{"preset":"quick","width":{"searcher":2},"dry_rounds":0,"max_agents":9},"prover":{"setup":"true","test_one":"t {file}","siblings":["../lib-a"]},"readiness":{"max_iter":1,"max_mutants":5,"per_hunk":1,"max_assertions":0},"related_repos":[{"name":"a","path":"../lib-a","branch":"main"}],"packs":["browser"],"generated_paths":["docs/api.xml"],"test_paths":["docs/**"],'"$SFKF"
sfgood "every key null" '"shared_branches":null,"dev_ports":null,"heavy_commands":null,"thoroughness":null,"prover":null,"readiness":null,"related_repos":null,"packs":null,"generated_paths":null,"test_paths":null,"known_failures":null'
sfgood "no key at all" ''
sfbad "a misspelt key" '"generated_path":["docs/api.xml"]' '"generated_path" is not a setting: did you mean "generated_paths"?'
sfbad "a key in another case" '"knownFailures":{}' 'did you mean "known_failures"?'
sfbad "a misspelt key inside prover" '"prover":{"setup":"true","sibling":["../lib-a"]}' '"prover.sibling" is not a setting: did you mean "prover.siblings"?'
sfwarn "a key like no other" '"team":"x"' '"team" is not a setting'
sfwarn "a project's own short key is not a slip" '"paths":["a"],"tasks":1,"exports":[1]' '"paths" is not a setting the harness reads'
sfbad "a short key one letter off" '"pack":[]' 'did you mean "packs"?'
sfgood "a commented-out key" '"_prover":{"setup":"x"},"//heavy_commands":["x"]'
sfbad "an agent width names no agent" '"thoroughness":{"width":{"sercher":2}}' 'thoroughness.width: "sercher"'
sfbad "a width on an agent that has none" '"thoroughness":{"width":{"review-judge":2}}' 'thoroughness.width: "review-judge"'
sfwarn "a hunter width below its floor" '"thoroughness":{"width":{"adversarial-reviewer":1}}' 'floor of 2'
sfwarn "a width above the cap" '"thoroughness":{"width":{"searcher":99}}' 'thoroughness.width.searcher'
# one refused value per remaining rule: <key it names>|<json>
while IFS='|' read -r k j; do sfbad "$k refused: $j" "$j" "$k"; done <<'SFCASES'
shared_branches|"shared_branches":[1]
test_runner_marker|"test_runner_marker":["x"]
measurement_lock|"measurement_lock":true
dev_ports|"dev_ports":[70000]
thoroughness must be an object|"thoroughness":"quick"
thoroughness.width|"thoroughness":{"width":{"searcher":0}}
thoroughness.dry_rounds|"thoroughness":{"dry_rounds":-1}
thoroughness.max_agents|"thoroughness":{"max_agents":0}
prover must be an object|"prover":["true"]
prover.setup|"prover":{"setup":true}
prover.test_one|"prover":{"setup":"true","test_one":["t"]}
readiness.max_iter|"readiness":{"max_iter":"2"}
readiness.per_hunk|"readiness":{"per_hunk":1.5}
readiness.max_assertions|"readiness":{"max_assertions":-1}
related_repos must be|"related_repos":{"name":"a"}
related_repos must be|"related_repos":["a"]
packs|"packs":"browser"
known_failures must be an object|"known_failures":"f.txt"
SFCASES
sfbad "a string for a list" '"shared_branches":"main"' 'shared_branches'
sfbad "a port that is a string" '"dev_ports":["3000"]' 'dev_ports'
sfbad "a heavy command that is no regex" '"heavy_commands":["(make"]' 'heavy_commands'
sfbad "a string for a boolean" '"lint_on_request_only":"true"' 'lint_on_request_only'
sfbad "an unknown preset" '"thoroughness":{"preset":"max"}' 'thoroughness.preset'
sfbad "a negative limit" '"readiness":{"max_mutants":-1}' 'readiness.max_mutants'
sfbad "a related repo without a branch" '"related_repos":[{"name":"a","path":"../lib-a"}]' 'related_repos[0].branch'
sfwarn "a related repo that is not there" '"related_repos":[{"name":"a","path":"../nope","branch":"main"}]' '../nope'
sfbad "generated_paths: its own reader's refusal" '"generated_paths":["**/*.cs"]' 'names no folder or file'
sfbad "test_paths: its own reader's refusal" '"test_paths":["../x"]' 'test_paths'
sfwarn "a generated path that matches no file" '"generated_paths":["docs/apii.xml"]' 'docs/apii.xml'
sfbad "known_failures: its own script's refusal" '"known_failures":{"file":".claude/project/known.txt"}' 'known_failures.failed'
sfbad "known_failures: no names file" "$(printf '%s' "$SFKF" | sed 's/known\.txt/gone.txt/')" 'known_failures.file cannot be read'
sfwarn "known_failures that no command uses" "$SFKF" 'test-verdict.cjs' 'dotnet test'
printf 'node x/test-verdict.cjs\n' > "$SFP/.claude/project/t.sh"; sfgood "known_failures used by a project script" "$SFKF" 'bash .claude/project/t.sh'; rm "$SFP/.claude/project/t.sh"
sfbad "prover.siblings: its own script's refusal" '"prover":{"setup":"true","siblings":["../nope"]}' '../nope does not exist'
sfwarn "a prover without setup" '"prover":{"siblings":["../lib-a"]}' 'prover.setup'
mkdir -p "$SFP/.claude/project/bin"; echo 'node x/test-verdict.cjs' > "$SFP/.claude/project/bin/t.sh"; sfgood "known_failures used by a script in a subfolder" "$SFKF" 'bash .claude/project/bin/t.sh'; rm -r "$SFP/.claude/project/bin"
sfset "$SFKF" 'dotnet test'; printf -- '- `known_failures`: put `scripts/test-verdict.cjs` into the Tests command, `node .claude/scripts/test-verdict.cjs --cmd x`\n' >> "$SFP/.claude/project.md"; SFO=$(node "$SFP/.claude/scripts/settings-check.cjs" 2>&1)
printf '%s' "$SFO" | grep -qF 'test-verdict.cjs' && ok "settings-check: the template's own text about test-verdict.cjs does not count as using it" || fail "settings-check: known_failures unused beside the template's text: '$SFO'"
ln -s /nowhere "$SFP/.claude/project/gone"; echo x > "$SFP/.claude/rules/packs"; sfgood "a dangling link in project/, and rules/packs a file" "$SFKF"; rm "$SFP/.claude/project/gone" "$SFP/.claude/rules/packs"
mv "$SFP/.claude/scripts/test-verdict.cjs" "$SFT/tv"; mkdir "$SFP/.claude/rules/project/guides-index.md"; sfset "$SFKF"; { [ "$SFRC" = 1 ] && ! printf '%s\n' "$SFO" | grep -qvE '^  (FAIL|WARN)  settings: ' && printf '%s' "$SFO" | grep -q 'test-verdict\.cjs'; } && ok "settings-check: whatever goes wrong is a FAIL line, never a stack trace" || fail "settings-check prints more than its own lines: '$(printf '%s' "$SFO" | head -c 300)'"
mv "$SFT/tv" "$SFP/.claude/scripts/test-verdict.cjs"; mv "$SFP/.claude/hooks/lib/review-paths.cjs" "$SFT/rp"
sfbad "a part of the harness it needs is missing" '' 'the check itself failed: Cannot find module'; mv "$SFT/rp" "$SFP/.claude/hooks/lib/review-paths.cjs"; rmdir "$SFP/.claude/rules/project/guides-index.md"
# .claude/ in a subfolder of the repo: the review's paths start at the repo's top
git init -q "$SFT/mono"; mkdir -p "$SFT/mono/app/docs"; cp -r "$SFP/.claude" "$SFT/mono/app/"; echo x > "$SFT/mono/app/docs/a"; SFKEEP=$SFP; SFP="$SFT/mono/app"
sfgood "generated_paths from the top of a repo that holds the project" '"generated_paths":["app/docs/a"]'
sfwarn "generated_paths written from a subfolder" '"generated_paths":["docs/a"]' 'docs/a'; SFP=$SFKEEP
[ ! -e "$SFP/.claude/worktrees" ] && ok "settings-check writes no worktree folder" || fail "settings-check made .claude/worktrees"
printf '# facts\n\n```json harness\n{\n"packs": [}\n}\n```\n' > "$SFP/.claude/project.md"; SFO=$(node "$SFP/.claude/scripts/settings-check.cjs" 2>&1); SFRC=$?
{ [ "$SFRC" = 1 ] && [ "$(printf '%s\n' "$SFO" | grep -c '^  FAIL  settings: .*does not parse')" = 1 ] && [ "$(printf '%s\n' "$SFO" | wc -l)" = 1 ]; } && ok "settings-check: a block that does not parse → one FAIL" || fail "settings-check: a block that does not parse: rc $SFRC, '$SFO'"
rm "$SFP/.claude/project.md"; node "$SFP/.claude/scripts/settings-check.cjs" >/dev/null 2>&1; [ $? = 0 ] && ok "settings-check: no project.md → nothing to say" || fail "settings-check: no project.md is an error"
sfindex() { printf -- '---\nload: always\n---\n| Guide | Consumers | Surface | Red run | Main |\n|---|---|---|---|---|\n| [t.md](t.md) | tester | %s | %s | x |\n' "$1" "$2" > "$SFP/.claude/rules/project/guides-index.md"; }
sfindex xunit test;   sfgood "Red run: test" ''
sfindex xunit drive;  sfgood "Red run: drive" ''
sfindex xunit '';     sfgood "an empty Red run" ''
sfindex xunit tests;  sfbad "Red run: tests" '' 'rules/project/guides-index.md'
sfindex '' test;      sfbad "Red run on a row with no Surface" '' 'Surface'
sfindex xunit test; sed -i 's/Red run/Red-Run/' "$SFP/.claude/rules/project/guides-index.md"; sfwarn "a column called Red-Run" '' 'Red-Run'
sfindex xunit tset; sed -i 's/Red run/red run/' "$SFP/.claude/rules/project/guides-index.md"; sfbad "a wrong value under a misspelt column" '' '"tset"'
sfindex xunit tests; mkdir -p "$SFP/.claude/rules/packs/p"; mv "$SFP/.claude/rules/project/guides-index.md" "$SFP/.claude/rules/packs/p/index.md"; sfbad "Red run in a pack's index" '' 'rules/packs/p/index.md'; rm -r "$SFP/.claude/rules/packs"
printf -- '| Guide | Consumers |\n|---|---|\n| a | b |\n' > "$SFP/.claude/rules/project/guides-index.md"; sfgood "an index without the columns" ''
rm -rf "$SFT"
# harness-check counts its FAIL lines; --update and --doctor print them, the doctor once
SFT=$(mktemp -d); mkdir -p "$SFT/.claude/scripts" "$SFT/.claude/hooks/lib"; cp "$H"/scripts/*.cjs "$SFT/.claude/scripts/"; cp "$H"/hooks/lib/*.cjs "$SFT/.claude/hooks/lib/"
sfwire() { # sfwire <json>: harness-check § 3's own lines on that install; prints what they print, then the FAILS they added
  printf '```json harness\n%s\n```\n' "$1" > "$SFT/.claude/project.md"
  (H="$SFT/.claude"; FAILS=0; ok() { echo "OK $1"; }; fail() { echo "FAILED $1"; FAILS=$((FAILS + 1)); }; eval "$(sed -n '/^  SETO=/,/^  if \[ "\$SETRC"/p' "$H0/scripts/harness-check.sh")"; echo "added $FAILS"); }
H0=$H; SFO=$(sfwire '{"dev_ports": "x", "packs": 1}'); { printf '%s\n' "$SFO" | grep -qx 'added 2' && ! printf '%s\n' "$SFO" | grep -q '^OK'; } && ok "harness-check § 3: two bad settings add two failures" || fail "harness-check § 3 with two bad settings: '$SFO'"
SFO=$(sfwire '{}'); { printf '%s\n' "$SFO" | grep -qx 'added 0' && printf '%s\n' "$SFO" | grep -q '^OK settings-check'; } && ok "harness-check § 3: good settings pass" || fail "harness-check § 3 with good settings: '$SFO'"
mv "$SFT/.claude/scripts/settings-check.cjs" "$SFT/gone"; SFO=$(sfwire '{}'); printf '%s\n' "$SFO" | grep -qx 'added 1' && ok "harness-check § 3: a check that cannot run is a failure" || fail "harness-check § 3 without the script: '$SFO'"; rm -rf "$SFT"
if [ "$H" = "$ROOT/core" ]; then
  SFT=$(mktemp -d); git -C "$SFT" init -q; mkdir "$SFT/.claude"; printf '```json harness\n{"packs": [], "dev_ports": 1}\n```\n' > "$SFT/.claude/project.md"; SFO=$(bash "$ROOT/install.sh" "$SFT" 2>&1); SFRC=$?
  { [ "$SFRC" = 0 ] && printf '%s\n' "$SFO" | grep -q 'FAIL  settings: dev_ports'; } && ok "a first install over an existing project.md prints its bad settings and exits 0" || fail "first install: rc $SFRC, '$(printf '%s' "$SFO" | tail -3)'"
  cp "$ROOT/project-template/project.md" "$SFT/.claude/project.md"; sed -i 's/"generated_paths": null/"generated_pathz": ["a"]/; s/"dev_ports": \[3000\]/"dev_ports": "3000"/' "$SFT/.claude/project.md"
  SFO=$(bash "$ROOT/install.sh" --update "$SFT" 2>&1); SFRC=$?
  { [ "$SFRC" = 0 ] && [ "$(printf '%s\n' "$SFO" | grep -c 'FAIL  settings: ')" -ge 1 ]; } && ok "install --update prints the settings' FAIL lines and still exits 0" || fail "install --update: rc $SFRC, '$(printf '%s' "$SFO" | tail -3)'"
  cat > "$SFT/.claude/scripts/harness-check.sh" <<'EOS'
node "$(dirname "$0")/settings-check.cjs"; echo "  FAIL  zz-other"; for i in 1 2 3 4; do echo "  PASS  p"; done; echo "harness-check: 2 FAILURE(S)"; exit 1
EOS
  SFO=$(bash "$ROOT/install.sh" --doctor "$SFT" 2>&1); SFRC=$?
  { [ "$SFRC" = 1 ] && [ "$(printf '%s\n' "$SFO" | grep -c 'FAIL  settings: dev_ports')" = 1 ] && [ "$(printf '%s\n' "$SFO" | grep -c 'FAIL  zz-other')" = 1 ] \
    && [ "$(printf '%s\n' "$SFO" | grep -n 'FAIL  settings: dev_ports' | cut -d: -f1)" -lt "$(printf '%s\n' "$SFO" | grep -n -- '--- harness-check:' | cut -d: -f1)" ]; } \
    && ok "install --doctor prints a settings FAIL once, before the slow self-check" || fail "install --doctor settings lines: rc $SFRC, '$(printf '%s' "$SFO" | tail -8)'"
  rm -rf "$SFT"
  # the template's own settings, and every key it lists, are known to the check
  SFT=$(mktemp -d); mkdir -p "$SFT/.claude/scripts" "$SFT/.claude/hooks/lib"; cp "$H"/scripts/*.cjs "$SFT/.claude/scripts/"; cp "$H"/hooks/lib/*.cjs "$SFT/.claude/hooks/lib/"; cp "$ROOT/project-template/project.md" "$SFT/.claude/"
  SFO=$(node "$SFT/.claude/scripts/settings-check.cjs" 2>&1); [ $? = 0 ] && [ -z "$SFO" ] && ok "settings-check: the template passes as shipped" || fail "settings-check on the template: '$SFO'"
  rm -rf "$SFT"
else echo "  SKIP  settings lines of install.sh, and the template (source repo only)"; fi

if [ "$SFALONE" = 1 ]; then
  echo
  if [ "$FAILS" -eq 0 ]; then echo "surface: ALL GREEN"; exit 0; fi
  echo "surface: $FAILS FAILURE(S)"; exit 1
fi
