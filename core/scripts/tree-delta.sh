#!/usr/bin/env bash
# tree-delta.sh <base> <snapshot dir>: the files that changed since an adversarial-review round's snapshot.
# Prints one "<kind>\t<path>" line per file whose `git diff <base>` patch differs from
# <snapshot dir>/files/<path>.patch, or that the snapshot lacks; <kind> is code, test or doc.
# The snapshot is what review-tree.sh snapshot writes: files/<path>.patch per tracked file, untracked.sha256
# for the untracked ones. .claude/ and project.md's `generated_paths` are left out there and here, by the same
# list (hooks/lib/review-paths.cjs); a path `test_paths` covers is a test. Untracked files are
# compared by that sha256; a file reviewed untracked and committed since counts as unchanged when its
# content still has the recorded sum. A file the snapshot had and today's diff no longer has (a revert,
# a deleted untracked file) is listed; a rename is its two paths. A missing snapshot prints "# no snapshot" first and lists every
# changed file. Run it from inside the tree under test. It writes nothing: no temp file, and
# GIT_OPTIONAL_LOCKS=0 keeps git from refreshing the index.
# tree-delta.sh --hunks <base> <snapshot dir> <file>: the hunks of today's `git diff <base> -- <file>` (an
# untracked file: its whole content) that no hunk in <snapshot dir>/files/<file>.patch matches on its
# base-side range (the -a,b of its @@ line) and its body (the lines after that line), byte for byte. The base
# never changes, so a hunk only shifted by lines elsewhere keeps its -a,b and is not printed, and a hunk
# whose body repeats another one's elsewhere is still told apart. A file absent from the snapshot prints all
# its hunks (none when it was reviewed untracked and still has the recorded sum); a path in neither today's
# diff nor the snapshot is a usage error. Used by the readiness re-check: fresh mutants go only on what a
# fix changed. A file in `generated_paths` is a usage error: nothing there is under review.
# Exit 0; 2, with nothing on stdout, on wrong usage, outside a git work tree, on a base that is not a commit, or when
# review-paths.cjs refuses a list.
set -u
export GIT_OPTIONAL_LOCKS=0
HUNKS=0; [ "${1:-}" = --hunks ] && { HUNKS=1; shift; }
if [ "$HUNKS" = 1 ]; then
  [ $# -eq 3 ] || { echo "usage: tree-delta.sh --hunks <base> <snapshot dir> <file>" >&2; exit 2; }
else
  [ $# -eq 2 ] || { echo "usage: tree-delta.sh <base> <snapshot dir> | --hunks <base> <snapshot dir> <file>" >&2; exit 2; }
fi
BASE=$1; SNAP=$2; FILE=${3:-}
case "$SNAP" in /*) ;; *) SNAP="$PWD/$SNAP" ;; esac
TOP=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "tree-delta: not inside a git work tree" >&2; exit 2; }
git rev-parse --verify -q "$BASE^{commit}" >/dev/null || { echo "tree-delta: '$BASE' is not a commit" >&2; exit 2; }
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks/lib" 2>/dev/null && pwd -P)/review-paths.cjs"
cd "$TOP" || exit 2
EX=(); OKAY=                           # the excludes, .claude/ first; "ok" says the reader ended well.
                                       # review-tree.sh holds the same loop: change both
while IFS= read -r -d '' p; do if [ "$p" = ok ]; then OKAY=1; else EX+=("$p"); fi
done < <(node "$LIB" pathspec && printf 'ok\0')
[ -n "$OKAY" ] || { echo "tree-delta: no list of excludes (see the error above): nothing was compared" >&2; exit 2; }
TESTRE=$(node "$LIB" test-regex) || { echo "tree-delta: no test_paths (see the error above): nothing was compared" >&2; exit 2; }
changed() { # changed <pathspec...>: today's changed paths, NUL-separated: tracked (a rename is its two), then untracked
  git diff --no-renames --name-only -z "$BASE" -- "$@"; git ls-files --others --exclude-standard -z -- "$@"
}
HAVE=0; [ -d "$SNAP/files" ] && [ -f "$SNAP/untracked.sha256" ] && [ ! -e "$SNAP/.partial" ] && HAVE=1   # .partial: review-tree.sh never finished it

kind() { # kind <path>: doc, test or code. When unsure, code: an unreviewed change must not drop out of the delta.
  local p="/$1" b="${1##*/}" x LC_ALL=C   # C: test_paths match bytes, as git's globs do in any locale
  x=${b##*.}; [ "$x" = "$b" ] && x=
  # doc: markup only, plus a few named plain-text files, wherever they sit (requirements.txt,
  # CMakeLists.txt and code under docs/ are code)
  case "$b" in
    *.md|*.mdx|*.markdown|*.rst|*.adoc) echo doc; return ;;
    LICENSE|LICENSE.txt|NOTICE|NOTICE.txt|AUTHORS|AUTHORS.txt|CHANGELOG|CHANGELOG.txt|README|README.txt) echo doc; return ;;
  esac
  [ -n "$TESTRE" ] && [[ $1 =~ $TESTRE ]] && { echo test; return; }   # the project's own test_paths
  # a test folder: a segment that is exactly test, tests, __tests__, spec or e2e, or a .NET X.Tests / X.Test
  # project (src/specs/ and src/ABTests/ are code)
  case "$p" in */test/*|*/tests/*|*/__tests__/*|*/spec/*|*/e2e/*|*?.Tests/*|*?.Test/*) echo test; return ;; esac
  # a test file name, and only for a source file (openapi-spec.yaml and src/ab-test.ts are code)
  case "$x" in
    js|jsx|ts|tsx|mjs|cjs|mts|cts|py|rb|go|rs|php|cs|java|kt|kts|scala|swift|groovy|c|cc|cpp|h|hpp|m|mm|dart|ex|exs|clj|lua|vue|svelte) ;;
    *) echo code; return ;;
  esac
  case "$b" in *.test.*|*.spec.*|*_test.*|*_spec.*|test_*) echo test; return ;; esac
  # a bare Test/Tests suffix is a test only where that is the convention (src/ABTest.ts is code)
  case "$b" in *Test.cs|*Tests.cs|*Test.java|*Tests.java|*Test.kt|*Tests.kt|*Test.scala|*Tests.scala|*Test.swift|*Tests.swift|*Test.groovy|*Tests.groovy) echo test; return ;; esac
  echo code
}
recorded() { # recorded <path>: the sha256 the snapshot recorded for that untracked path, or nothing
  awk -v p="$1" '{ h = $1; sub(/^[0-9a-f]+  /, ""); if ($0 == p) { print h; exit } }' "$SNAP/untracked.sha256"
}
same_sum() { # same_sum <path>: the file exists and its content has the sum the snapshot recorded
  local s; s=$(recorded "$1"); [ -n "$s" ] && [ -f "$1" ] && [ "$(sha256sum < "$1" | cut -d' ' -f1)" = "$s" ]
}
emit() { printf '%s\t%s\n' "$(kind "$1")" "$1"; }
hunks_not_in() { # hunks_not_in <old patch> <new patch>: the new patch's hunks (base range + body) the old one lacks
  awk 'function flush() { if (inh) { if (pass == 1) seen[body] = 1; else if (!(body in seen)) printf "%s", hunk }
                          inh = 0; body = ""; hunk = "" }
       BEGIN { pass = 1 }
       { p = (FILENAME == ARGV[1]) ? 1 : 2; if (p != pass) { flush(); pass = p } }
       /^@@ / { flush(); inh = 1; hunk = $0 "\n"; body = $2 "\n"; next }
       inh { body = body $0 "\n"; hunk = hunk $0 "\n" }
       END { flush() }' "$1" "$2"
}
if [ "$HUNKS" = 1 ]; then
  case "$FILE" in /*) FILE=${FILE#"$TOP"/} ;; esac
  if [ ${#EX[@]} -gt 1 ] && [ -n "$(changed "$FILE" | tr '\0' '\n')" ] && [ -z "$(changed "$FILE" "${EX[@]:1}" | tr '\0' '\n')" ]; then
    echo "tree-delta --hunks: '$FILE' is in generated_paths, not under review" >&2; exit 2
  fi
  IN_DIFF=0; IN_SNAP=0
  { ! git diff --quiet "$BASE" -- "$FILE" 2>/dev/null || [ -n "$(git ls-files --others --exclude-standard -- "$FILE")" ]; } && IN_DIFF=1
  { [ "$HAVE" = 1 ] && { [ -f "$SNAP/files/$FILE.patch" ] || [ -n "$(recorded "$FILE")" ]; }; } && IN_SNAP=1
  [ "$IN_DIFF$IN_SNAP" = 00 ] && { echo "tree-delta --hunks: '$FILE' is in neither today's diff against $BASE nor the snapshot (a path from the repository root?)" >&2; exit 2; }
  if git ls-files --error-unmatch -- "$FILE" >/dev/null 2>&1 || ! [ -e "$FILE" ]; then
    NEW() { git diff "$BASE" -- "$FILE"; }
  else                                   # untracked: its whole content is the change
    NEW() { git diff --no-index -- /dev/null "$FILE"; }
  fi
  if [ "$HAVE" = 1 ] && [ -f "$SNAP/files/$FILE.patch" ]; then hunks_not_in "$SNAP/files/$FILE.patch" <(NEW)
  elif [ "$HAVE" = 1 ] && same_sum "$FILE"; then :
  else hunks_not_in /dev/null <(NEW); fi
  exit 0
fi
NL=$'\n'; DONE=$NL                     # the paths of today's change, one per line (bash 3.2: no assoc arrays)
seen() { case "$DONE" in *"$NL$1$NL"*) return 0 ;; esac; return 1; }

{
  while IFS= read -r -d '' f; do        # tracked: today's diff against the base
    DONE="$DONE$f$NL"
    if [ "$HAVE" = 0 ]; then emit "$f"
    elif [ -f "$SNAP/files/$f.patch" ]; then cmp -s <(git diff "$BASE" -- "$f") "$SNAP/files/$f.patch" || emit "$f"
    else same_sum "$f" || emit "$f"; fi
  done < <(git diff --no-renames --name-only -z "$BASE" -- . "${EX[@]}")   # a rename is its two paths
  while IFS= read -r -d '' f; do        # untracked now: new since the snapshot, or another content
    DONE="$DONE$f$NL"
    { [ "$HAVE" = 1 ] && same_sum "$f"; } || emit "$f"
  done < <(git ls-files --others --exclude-standard -z -- . "${EX[@]}")
  if [ "$HAVE" = 1 ] && [ ${#EX[@]} -gt 1 ]; then   # a snapshot from before generated_paths was set holds
    while IFS= read -r -d '' f; do DONE="$DONE$f$NL"; done < <(changed . ':!.claude')   # them: no change since
  fi
  if [ "$HAVE" = 1 ]; then              # in the snapshot, gone from today's change
    while IFS= read -r -d '' p; do
      f=${p#./}; f=${f%.patch}; seen "$f" || emit "$f"
    done < <(cd "$SNAP/files" && find . -type f -name '*.patch' -print0)
    while IFS= read -r line; do
      f=${line#*  }; [ -n "$f" ] && ! seen "$f" && emit "$f"
    done < "$SNAP/untracked.sha256"
  fi
} | LC_ALL=C sort -u | { [ "$HAVE" = 1 ] || echo '# no snapshot'; cat; }
exit 0
