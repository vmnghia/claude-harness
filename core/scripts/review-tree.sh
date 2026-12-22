#!/usr/bin/env bash
# review-tree.sh [--tree <dir>] <subcommand>: the change under review, in the top folder of <dir> (default:
# the current one). The one home of what a review leaves out: `.claude/`, and the `generated_paths` of the
# project.md beside this script (hooks/lib/review-paths.cjs), not of the tree, which may have no .claude/.
#   pathspec [--generated]            the excludes, shell-quoted on one line, to paste after `git diff <base> -- .`;
#                                     --generated: the project's only (an empty line without the key)
#   diff <base> [--stat | --cached]   the diff
#   untracked                         the untracked, non-ignored files
#   hash <base>                       the case file's `tree`: the diff, then every untracked file's sha256
#   snapshot <base> <dir>             the round's snapshot, which tree-delta.sh compares with: diff.patch,
#                                     files/<path>.patch, tracked.sha256, untracked.sha256. <dir> is absolute or
#                                     from the caller's folder; an old snapshot there is replaced
#   excluded <base>                   the changed files `pathspec --generated` leaves out, one per line, so that a
#                                     hand edit among them is seen: also one under .claude/ that a project glob covers
# `hash` and `snapshot` run the commands guides/adversarial-review.md held until 2026-12-22, so without the key a
# case file from before still compares equal: change neither a flag nor an order there.
# Exit 0; 2, with nothing on stdout, on wrong usage, outside a git work tree, on a base that is not a commit, when
# review-paths.cjs refuses the list, or when git fails: half an answer would read as a whole one.
set -u
export GIT_OPTIONAL_LOCKS=0
die() { echo "review-tree: $1" >&2; exit 2; }
USAGE="usage: review-tree.sh [--tree <dir>] pathspec [--generated] | diff <base> [--stat | --cached] | untracked | hash <base> | snapshot <base> <dir> | excluded <base>"
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks/lib" 2>/dev/null && pwd -P)/review-paths.cjs"
TREE=.
[ "${1:-}" = --tree ] && { [ $# -ge 2 ] || die "$USAGE"; TREE=$2; shift 2; }
CMD=${1:-}; [ $# -gt 0 ] && shift
BASE=; OPT=; OUT=
case "$CMD" in
  pathspec) [ $# -eq 0 ] || { [ $# -eq 1 ] && [ "$1" = --generated ]; } || die "$USAGE"; OPT=${1:-} ;;
  untracked) [ $# -eq 0 ] || die "$USAGE" ;;
  hash|excluded) [ $# -eq 1 ] || die "$USAGE"; BASE=$1 ;;
  snapshot) [ $# -eq 2 ] && [ -n "$2" ] || die "$USAGE"; BASE=$1; OUT=$2; case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac ;;
  diff) for a in "$@"; do
          case "$a" in
            --stat|--cached) [ -z "$OPT" ] || die "$USAGE"; OPT=$a ;;
            -*) die "$USAGE" ;;
            *) [ -z "$BASE" ] || die "$USAGE"; BASE=$a ;;
          esac
        done; [ -n "$BASE" ] || die "$USAGE" ;;
  *) die "$USAGE" ;;
esac

# EX: the excludes, .claude/ first; the project's own are the rest. The last item says the reader ended well:
# a process substitution has no exit status. tree-delta.sh holds the same loop: change both.
EX=(); OKAY=
while IFS= read -r -d '' p; do if [ "$p" = ok ]; then OKAY=1; else EX+=("$p"); fi
done < <(node "$LIB" pathspec && printf 'ok\0')
[ -n "$OKAY" ] || die "no list of excludes (see the error above): nothing was read"

if [ "$CMD" = pathspec ]; then
  line=; for p in "${EX[@]}"; do
    [ "$OPT" = --generated ] && [ "$p" = ':!.claude' ] && continue
    line="$line${line:+ }'$(printf '%s' "$p" | sed "s/'/'\\\\''/g")'"
  done
  printf '%s\n' "$line"; exit 0
fi

TOP=$(cd "$TREE" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null) || die "'$TREE' is not inside a git work tree"
cd "$TOP" || die "cannot enter $TOP"
[ "$CMD" = untracked ] || git rev-parse --verify -q "$BASE^{commit}" >/dev/null || die "'$BASE' is not a commit"

T=$(mktemp -d) || die "no temporary folder"; trap 'rm -rf "$T"' EXIT
run() { # run <file in $T> <git args...>: git's output goes to a file first, so a failure prints nothing to stdout
  local out="$T/$1"; shift; git "$@" > "$out" || die "git failed (see the error above): git $1"
}
sums() { sort -z "$T/untracked" | xargs -0 -r sha256sum; }

case "$CMD" in
  diff) run out diff ${OPT:+"$OPT"} "$BASE" -- . "${EX[@]}"; cat "$T/out" ;;
  untracked) run out ls-files --others --exclude-standard -- . "${EX[@]}"; cat "$T/out" ;;
  hash)
    run diff diff "$BASE" -- . "${EX[@]}"; run untracked ls-files --others --exclude-standard -z -- . "${EX[@]}"
    { cat "$T/diff"; sums; } | sha256sum ;;
  snapshot)
    # <dir> is emptied first, so only a snapshot may be there: a whole one, or a half-done one, which .partial marks
    # from the first write to the last (tree-delta.sh takes that one for none)
    if [ -e "$OUT" ] && { [ ! -d "$OUT" ] || [ -n "$(ls -A "$OUT")" ]; }; then
      { [ -d "$OUT" ] && ! ls -A "$OUT" | grep -qvxE 'files|diff\.patch|tracked\.sha256|untracked\.sha256|\.partial' \
          && { [ -e "$OUT/.partial" ] || { [ -d "$OUT/files" ] && [ -f "$OUT/diff.patch" ] && [ -f "$OUT/tracked.sha256" ] && [ -f "$OUT/untracked.sha256" ]; }; }; } \
        || die "$OUT is not a snapshot this script finished or began: not replaced. If nothing in it is needed, remove it yourself"
    fi
    { mkdir -p "$OUT" && : > "$OUT/.partial" && rm -rf "$OUT/files" "$OUT/diff.patch" "$OUT/tracked.sha256" "$OUT/untracked.sha256" \
        && mkdir "$OUT/files"; } || die "cannot write $OUT"
    run diff diff "$BASE" -- . "${EX[@]}"
    # --no-renames, here and in tree-delta.sh: a rename is its two paths
    run names -c core.quotePath=false diff --no-renames --name-only -z "$BASE" -- . "${EX[@]}"
    run untracked ls-files --others --exclude-standard -z -- . "${EX[@]}"
    cat "$T/diff" > "$OUT/diff.patch" || die "cannot write $OUT"
    while IFS= read -r -d '' f; do
      mkdir -p "$OUT/files/$(dirname -- "$f")" && git diff "$BASE" -- "$f" > "$OUT/files/$f.patch" || die "no patch of '$f' (see the error above): $OUT is not finished"
    done < "$T/names"
    (cd "$OUT/files" && find . -type f -name '*.patch' -print0 | sort -z | xargs -0 -r sha256sum) > "$OUT/tracked.sha256" || die "cannot write $OUT"
    sums > "$OUT/untracked.sha256"   # not checked: sha256sum fails on a dangling link, which has no content to record
    rm "$OUT/.partial" || die "cannot finish $OUT"
    ;;
  excluded)
    [ ${#EX[@]} -gt 1 ] || exit 0
    IN=(); for p in "${EX[@]:1}"; do IN+=(":(glob)${p#':(exclude,glob)'}"); done   # the same globs, asked for instead of left out
    run names diff --no-renames --name-only -z "$BASE" -- "${IN[@]}"
    run untracked ls-files --others --exclude-standard -z -- "${IN[@]}"
    cat "$T/names" "$T/untracked" | tr '\0' '\n' | LC_ALL=C sort -u
    ;;
esac
exit 0
