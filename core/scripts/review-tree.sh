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
#   excluded <base>                   the changed files `generated_paths` left out, one per line, so that a hand
#                                     edit among them is seen (.claude/ is not listed)
# `hash` and `snapshot` run the commands guides/adversarial-review.md held until 2026-12-22, so without the key a
# case file from before still compares equal: change neither a flag nor an order there.
# Exit 0; 2, with nothing on stdout, on wrong usage, outside a git work tree, on a base that is not a commit, or when
# review-paths.cjs refuses the list.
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
# a process substitution has no exit status.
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

case "$CMD" in
  diff) git diff ${OPT:+"$OPT"} "$BASE" -- . "${EX[@]}" ;;
  untracked) git ls-files --others --exclude-standard -- . "${EX[@]}" ;;
  hash) { git diff "$BASE" -- . "${EX[@]}"; git ls-files --others --exclude-standard -z -- . "${EX[@]}" | sort -z | xargs -0 -r sha256sum; } | sha256sum ;;
  snapshot)
    # <dir> is wiped first, so only a snapshot may be there
    [ ! -e "$OUT" ] || { [ -d "$OUT" ] && ! ls -A "$OUT" | grep -qvxE 'files|diff\.patch|tracked\.sha256|untracked\.sha256'; } \
      || die "$OUT holds something other than a snapshot: not replaced"
    rm -rf "$OUT" && mkdir -p "$OUT/files" || die "cannot write $OUT"
    git diff "$BASE" -- . "${EX[@]}" > "$OUT/diff.patch" || die "git diff failed: $OUT is not a snapshot"
    # --no-renames, here and in tree-delta.sh: a rename is its two paths
    git -c core.quotePath=false diff --no-renames --name-only -z "$BASE" -- . "${EX[@]}" \
      | while IFS= read -r -d '' f; do
          mkdir -p "$OUT/files/$(dirname -- "$f")"
          git diff "$BASE" -- "$f" > "$OUT/files/$f.patch"
        done
    (cd "$OUT/files" && find . -type f -name '*.patch' -print0 | sort -z | xargs -0 -r sha256sum) > "$OUT/tracked.sha256"
    git ls-files --others --exclude-standard -z -- . "${EX[@]}" | sort -z | xargs -0 -r sha256sum > "$OUT/untracked.sha256"
    ;;
  excluded)
    [ ${#EX[@]} -gt 1 ] || exit 0
    IN=(); for p in "${EX[@]:1}"; do IN+=(":(glob)${p#':(exclude,glob)'}"); done   # the same globs, asked for instead of left out
    { git diff --no-renames --name-only -z "$BASE" -- "${IN[@]}" ':!.claude'
      git ls-files --others --exclude-standard -z -- "${IN[@]}" ':!.claude'; } | tr '\0' '\n' | LC_ALL=C sort -u
    ;;
esac
