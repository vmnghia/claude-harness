#!/usr/bin/env bash
# install.sh [--update | --doctor] <target-repo>
#
# Installs the harness core into <target-repo>/.claude/ by copying, so every relative link
# (agents → ../rules/…) keeps working and Claude Code discovers it natively.
#
#   (no flag)  first install. Refuses to overwrite any existing file it didn't install; merges
#              hook registrations into an existing .claude/settings.json; seeds .claude/project.md
#              from project-template/ only if absent.
#   --update   re-copies core and the selected packs. A file whose hash still matches the manifest (nobody edited it) is
#              replaced; an edited file is kept, and when core changed it since the version last
#              installed or offered, the new version is written next to it as <file>.harness-new for
#              you to merge, once: the manifest then records that version as the file's base.
#              A file that left core, or whose pack is no longer selected, is retired (moved) to .claude/.harness-retired/<version>/
#              when unedited; an edited one is kept, with a warning.
#   --doctor   reports edited, missing and outdated files against the manifest and this core, then
#              runs the installed harness-check.
#
# All three warn, and change nothing, about a file the SubagentStart hook (hooks/role-context.sh) cannot
# inject for a role in hooks/role-context.json; --doctor also says which roles lose the project's
# load: always rules and whether this Claude Code ignores omitClaudeMd.
#
# Packs: packs/<name>/ mirrors .claude/ (packs/<name>/<path> installs at .claude/<path>); the
# project chooses them with the "packs" key of the json harness block in .claude/project.md. Absent
# or null = every pack (so does a harness block that does not parse, with a warning), [] = core
# only. A pack's `requires` file (one pack name per line) is never installed; --update and
# --doctor follow the selection; one that names an unknown pack or leaves a requirement out is
# refused.
#
# The manifest, .claude/.harness-manifest, records the core version, the resolved packs and one
# "<sha256>  <path>" line per installed file. Needs: bash, git, node ≥18, sha256sum.

set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"
CORE="$SRC/core"
MODE=install
case "${1:-}" in --update) MODE=update; shift;; --doctor) MODE=doctor; shift;; -h|--help) sed -n '2,/^[^#]/p' "$0" | grep '^#'; exit 0;; esac
[ $# -eq 1 ] || { echo "usage: install.sh [--update | --doctor] <target-repo>" >&2; exit 64; }
TARGET="$(cd "$1" && pwd)"
DEST="$TARGET/.claude"
MAN="$DEST/.harness-manifest"
git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "install: $TARGET is not a git repo" >&2; exit 2; }
VERSION="$(git -C "$SRC" describe --always --dirty 2>/dev/null || echo uncommitted)"

hash() { sha256sum "$1" | cut -d' ' -f1; }
# The manifest records the source as ~/… when it lives under $HOME, so a tracked manifest doesn't carry
# one developer's absolute home path (2026-10-21).
case "$SRC" in "$HOME"/*) SRC_DISP="~/${SRC#"$HOME"/}";; *) SRC_DISP="$SRC";; esac
core_files() { (cd "$CORE" && find . -type f ! -name settings.json | sed 's|^\./||' | sort); }
known_packs() { [ -d "$SRC/packs" ] && (cd "$SRC/packs" && find . -mindepth 1 -maxdepth 1 -type d | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//') || true; }   # byte order, as selected_packs' JS sort: doctor compares them
harness_block_unparsed() { # is there a json harness block in .claude/project.md that JSON.parse rejects? (project-config.cjs prints nothing for that and for a missing file, block or key alike)
  node -e 'const fs=require("fs"); let md; try { md=fs.readFileSync(process.argv[1],"utf8") } catch { process.exit(1) }
    const m=md.match(/```json harness\s*\n([\s\S]*?)\n```/); if (!m) process.exit(1)
    try { JSON.parse(m[1]); process.exit(1) } catch { process.exit(0) }' "$TARGET/.claude/project.md" 2>/dev/null
}
selected_packs() { # the "packs" key of project.md, resolved, sorted, de-duplicated: absent/null/bad JSON → every pack, [] → none, a non-list → exit 2 (2026-12-02)
  local v; v=$(CLAUDE_PROJECT_DIR="$TARGET" node "$CORE/hooks/lib/project-config.cjs" packs 2>/dev/null || true)
  if [ -z "$v" ]; then
    harness_block_unparsed && echo "  packs: the harness block in .claude/project.md did not parse → every pack" >&2
    known_packs; return
  fi
  case "$v" in "["*) ;; *) echo "install: \"packs\" in .claude/project.md must be a list of pack names" >&2; exit 2;; esac
  node -e 'console.log([...new Set(JSON.parse(process.argv[1]).map(String))].sort().join(" "))' "$v" 2>/dev/null || known_packs
}
check_selection() { # check_selection <names>: exit 2 before any write on an unknown pack or a missing requirement
  local known p r; local -a names; known=" $(known_packs) "; read -ra names <<< "$1"   # an array, so a "*" in a name is never a glob
  for p in ${names[@]+"${names[@]}"}; do
    case "$known" in *" $p "*) ;; *) echo "install: unknown pack \"$p\" (known: $(known_packs))" >&2; exit 2;; esac
  done
  for p in ${names[@]+"${names[@]}"}; do
    [ -f "$SRC/packs/$p/requires" ] || continue
    while read -r r || [ -n "$r" ]; do
      [ -n "$r" ] || continue
      case " $1 " in *" $r "*) ;; *) echo "install: pack \"$p\" requires \"$r\": add it to \"packs\" in .claude/project.md" >&2; exit 2;; esac
    done < "$SRC/packs/$p/requires"
  done
}
install_set() { # install_set: "<abs source>TAB<rel path>" per file to install: core (minus settings.json), then each selected pack (minus requires). Exits 2 on a path two sources share.
  local -A owner=(); local f p; local -a names; read -ra names <<< "$PACKS"
  while read -r f; do owner[$f]=core; printf '%s\t%s\n' "$CORE/$f" "$f"; done < <(core_files)
  for p in ${names[@]+"${names[@]}"}; do
    while read -r f; do
      [ -z "${owner[$f]:-}" ] || { echo "install: $f is in both ${owner[$f]} and $p" >&2; exit 2; }
      owner[$f]=$p; printf '%s\t%s\n' "$SRC/packs/$p/$f" "$f"
    done < <(cd "$SRC/packs/$p" && find . -type f ! -path ./requires | sed 's|^\./||' | sort)
  done
}
in_set() { [ -n "${INSET[$1]:-}" ]; }   # in_set <rel>: is it in the current install_set? ${INSET[<rel>]} is its source file
load_set() { local src f; declare -gA INSET=(); SET=$(install_set); while IFS=$'\t' read -r src f; do INSET[$f]=$src; done <<< "$SET"; }
man_hash() { [ -f "$MAN" ] && awk -v p="$1" '$2==p {print $1}' "$MAN"; }
man_entries() { grep -vE '^(#|version |source |packs( |$))' "$MAN"; }   # "<hash>  <path>" lines; header lines by prefix, so a pre-2026-10-19 2-line header parses too

merge_settings() { # merge core hook registrations into DEST/settings.json, skipping duplicates
  node -e '
    const fs=require("fs"), [core,dest]=process.argv.slice(1);
    const c=JSON.parse(fs.readFileSync(core,"utf8"));
    const d=fs.existsSync(dest)?JSON.parse(fs.readFileSync(dest,"utf8")):{};
    d.hooks=d.hooks||{}; let added=0;
    for (const [ev,groups] of Object.entries(c.hooks||{})) {
      d.hooks[ev]=d.hooks[ev]||[];
      for (const g of groups) {
        let t=d.hooks[ev].find(x=>(x.matcher||"")===(g.matcher||""));
        if (!t) { t={...(g.matcher?{matcher:g.matcher}:{}),hooks:[]}; d.hooks[ev].push(t); }
        for (const h of g.hooks) if (!t.hooks.some(x=>x.command===h.command)) { t.hooks.push(h); added++; }
      }
    }
    // only when something changed: re-serialising an unchanged file reformats it (tabs became two spaces
    // on every --update, a whitespace-only diff, 2026-12-03)
    if (added || !fs.existsSync(dest)) fs.writeFileSync(dest, JSON.stringify(d,null,2)+"\n");
    console.log("  settings.json: "+added+" hook registration(s) added");' "$CORE/settings.json" "$DEST/settings.json"
}

write_manifest() { # write_manifest <file listing "<hash>  <path>" lines>
  { echo "# claude-code-harness manifest — do not edit"; echo "version $VERSION"; echo "source $SRC_DISP"; echo "packs${PACKS:+ $PACKS}"; cat "$1"; } > "$MAN"
}

ensure_ignore() { # ensure_ignore <repo>: .claude/runs/ holds run logs and review case files, .claude/logs/ hook logs; never commit them
  local gi="$1/.gitignore" d src lp="" lsrc=""
  for d in .claude/runs/ .claude/logs/; do
    grep -qxF "$d" "$gi" 2>/dev/null && continue
    # Already ignored, from any source? Then nothing to add. Until 2026-12-17 only a repo .gitignore
    # counted (2026-11-06: a global excludes file or .git/info/exclude does not reach teammates), so
    # every --update wrote the project's tracked .gitignore in a clone that ignores .claude/ for
    # itself. That reach is now a notice, one per run: such a source is the clone's own.
    src=$(git -C "$1" check-ignore -v "$d" 2>/dev/null | cut -d: -f1 || true)
    if [ -n "$src" ]; then
      case "$src" in
        /*|.git/info/exclude) lp="$lp${lp:+ and }$d"; case " $lsrc " in *" $src "*) ;; *) lsrc="$lsrc${lsrc:+ }$src" ;; esac ;;
        *) echo "  .gitignore: $d already ignored ($src), nothing added" ;;
      esac
      continue
    fi
    if [ -s "$gi" ] && [ "$(tail -c1 "$gi" | od -An -c | tr -d ' ')" != '\n' ]; then echo >> "$gi"; fi
    echo "$d" >> "$gi"; echo "  .gitignore: added $d"
  done
  [ -z "$lp" ] || echo "  .gitignore: $lp ignored for this clone only ($lsrc), nothing added: teammates' clones are not covered"
}

esm_notice() { # esm_notice: in a "type": "module" host, .js under .claude/ loads as ESM (hooks/lib/esm-js.cjs)
  local o; o=$(node "$DEST/hooks/lib/esm-js.cjs" "$DEST" 2>/dev/null) || return 0
  printf '%s\n' "$o" | grep -q '^type module' || return 0
  echo "  notice: package.json says \"type\": \"module\", so a .js under .claude/ loads as an ES module and require() throws."
  echo "          Write project hooks and scripts there as .cjs (CommonJS) or .mjs; harness-check fails on a .js."
  printf '%s\n' "$o" | sed -n 's|^esm |          rename to .cjs or .mjs: .claude/|p'
}

settings_notice() { # settings_notice: what settings-check.cjs says about project.md; the caller's exit code does not change
  [ -f "$DEST/scripts/settings-check.cjs" ] && node "$DEST/scripts/settings-check.cjs" 2>&1 || true
}

version_lt() { # version_lt <a> <b>: is dotted version a older than b, field by field as numbers (2.1.99 < 2.1.271)
  local IFS=. i; local -a a b; read -ra a <<< "$1"; read -ra b <<< "$2"
  for i in 0 1 2; do
    [ "$((10#${a[i]:-0}))" -lt "$((10#${b[i]:-0}))" ] && return 0
    [ "$((10#${a[i]:-0}))" -gt "$((10#${b[i]:-0}))" ] && return 1
  done; return 1
}
role_context_notice() { # role_context_notice [doctor]: files the SubagentStart hook cannot inject, from hooks/lib/role-context.cjs --plan per role of the installed map; doctor adds what the narrow agents lose
  local rc="$DEST/hooks/lib/role-context.cjs" role entries where n p room crowded chunks="" big="" helpers="" others="" v T=$'\t'
  local -A roles_of=() size_of=()
  command -v node >/dev/null 2>&1 && [ -f "$rc" ] || return 0
  while IFS=$'\t' read -r role entries; do
    [ -n "$role" ] || continue
    entries="$T$entries$T"   # a helper: the project index, not project-always (doctor's line)
    case "$entries" in *"${T}rules/project/guides-index.md$T"*) case "$entries" in *"${T}project-always$T"*) ;; *) helpers="${helpers:+$helpers, }$role";; esac;; esac
    crowded=""
    while IFS=$'\t' read -r where n p; do
      [ "$where" = read ] || continue
      room=$(CLAUDE_PROJECT_DIR="$TARGET" node "$rc" --room "$p" 2>/dev/null </dev/null) || continue
      [[ $n =~ ^[0-9]+$ && $room =~ ^[0-9]+$ ]] || continue
      if [ "$n" -le "$room" ]; then crowded="${crowded:+$crowded, }$p"; continue; fi
      [ -n "${size_of[$p]+x}" ] || { big="$big$p"$'\n'; size_of[$p]="$n $room"; }   # one line per file, its roles in map order
      roles_of[$p]="${roles_of[$p]:+${roles_of[$p]}, }$role"
    done < <(CLAUDE_PROJECT_DIR="$TARGET" node "$rc" --plan "$role" 2>/dev/null </dev/null)
    [ -z "$crowded" ] || chunks="$chunks  warning: $role's files need more than four chunks: $crowded are left out and named for reading."$'\n'
  done < <(CLAUDE_PROJECT_DIR="$TARGET" node "$rc" --roles 2>/dev/null </dev/null)
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    read -r n room <<< "${size_of[$p]}"; room=$(printf '%d,%03d' $((room / 1000)) $((room % 1000)))
    if [ "$p" = CLAUDE.md ]; then echo "  warning: root CLAUDE.md is $n characters, over the $room a hook can inject: ${roles_of[$p]} are told to Read it instead. Split it, or move sections into rules/project/."
    else echo "  warning: $p is $n characters, over the $room a hook can inject: ${roles_of[$p]} are told to Read it instead. Split it."; fi
  done <<< "$big"
  printf '%s' "$chunks"
  [ "${1:-}" = doctor ] || return 0
  while IFS= read -r p; do [ -z "$p" ] || [ "$p" = .claude/rules/project/guides-index.md ] || others=1; done < <(CLAUDE_PROJECT_DIR="$TARGET" node "$rc" --project-always 2>/dev/null </dev/null)
  [ -z "$others" ] || [ -z "$helpers" ] || echo "  role context: $helpers receive rules/project/guides-index.md only (no other load: always project rule)"
  v=$(claude --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
  [ -n "$v" ] && version_lt "$v" 2.1.271 && echo "  role context: Claude Code $v ignores omitClaudeMd (needs 2.1.271): the saving is inactive"
  return 0
}

case "$MODE" in
install)
  [ -f "$MAN" ] && { echo "install: already installed ($MAN). Use --update." >&2; exit 2; }
  PACKS=$(selected_packs); check_selection "$PACKS"
  load_set   # exits 2 on a path two sources share, before anything is written
  CONFLICTS=$(printf '%s\n' "$SET" | while IFS=$'\t' read -r src f; do [ -e "$DEST/$f" ] && echo "$f"; done || true)
  if [ -n "$CONFLICTS" ]; then
    echo "install: these files already exist in $DEST and would be overwritten:" >&2
    echo "$CONFLICTS" | sed 's/^/  /' >&2
    echo "Move them aside (or merge them after installing), then re-run." >&2
    exit 2
  fi
  mkdir -p "$DEST"; TMP=$(mktemp)
  printf '%s\n' "$SET" | while IFS=$'\t' read -r src f; do
    mkdir -p "$DEST/$(dirname "$f")"; cp -p "$src" "$DEST/$f"; echo "$(hash "$DEST/$f")  $f" >> "$TMP"
  done
  merge_settings
  if [ -e "$DEST/project.md" ]; then echo "  project.md: kept existing"
  else cp "$SRC/project-template/project.md" "$DEST/project.md"; echo "  project.md: seeded from template, fill in the TODOs"; fi
  write_manifest "$TMP"; rm -f "$TMP"
  ensure_ignore "$(dirname "$DEST")"
  esm_notice
  role_context_notice
  settings_notice
  echo "installed $(printf '%s\n' "$SET" | wc -l) files, version $VERSION, into $DEST"
  echo "next: fill in $DEST/project.md, then run: bash $DEST/scripts/harness-check.sh"
  ;;
update)
  [ -f "$MAN" ] || { echo "update: no manifest at $MAN. Run a plain install first." >&2; exit 2; }
  OLD_SRC=$(sed -n 's/^source //p' "$MAN" | head -1)
  [ -n "$OLD_SRC" ] && [ "$OLD_SRC" != "$SRC_DISP" ] && echo "  source changed: $OLD_SRC → $SRC_DISP (harness edits now belong in the new source)"
  PACKS=$(selected_packs); check_selection "$PACKS"
  load_set   # nothing is written before the selection is known to be valid
  TMP=$(mktemp); NEW=0; UPD=0; KEPT=0; LOCAL=0
  while IFS=$'\t' read -r src f; do
    if [ ! -e "$DEST/$f" ]; then
      mkdir -p "$DEST/$(dirname "$f")"; cp -p "$src" "$DEST/$f"; NEW=$((NEW+1))
    elif [ "$(hash "$DEST/$f")" = "$(hash "$src")" ]; then :
    elif [ "$(hash "$DEST/$f")" = "$(man_hash "$f")" ]; then
      cp -p "$src" "$DEST/$f"; UPD=$((UPD+1))
    elif [ "$(hash "$src")" = "$(man_hash "$f")" ]; then
      LOCAL=$((LOCAL+1)); echo "$(man_hash "$f")  $f" >> "$TMP"; continue   # edited locally, core unchanged since its base: nothing to merge
    else
      # Edited locally and changed in core: offer the new version once. The manifest records it as the
      # file's new base, so the next run offers nothing until core changes it again (2026-11-06: every
      # run rewrote every edited file's .harness-new, even at the same version).
      cp -p "$src" "$DEST/$f.harness-new"; KEPT=$((KEPT+1)); echo "  edited locally, kept: $f (core changed it: merge $f.harness-new, then delete it)"
      echo "$(hash "$src")  $f" >> "$TMP"; continue
    fi
    echo "$(hash "$DEST/$f")  $f" >> "$TMP"
  done <<< "$SET"
  RET=0   # files that left core or whose pack is no longer selected: retire unedited ones (a move, reversible), keep edited ones (2026-10-21)
  while read -r h f; do
    in_set "$f" && continue
    [ -e "$DEST/$f" ] || continue
    if [ "$(hash "$DEST/$f")" = "$h" ]; then
      RT="$DEST/.harness-retired/$VERSION/$f"; k=1; while [ -e "$RT" ]; do RT="$DEST/.harness-retired/$VERSION/$f.$k"; k=$((k+1)); done   # never overwrite an earlier retired copy
      mkdir -p "$(dirname "$RT")"; mv "$DEST/$f" "$RT"
      RET=$((RET+1)); echo "  retired: $f (→ .harness-retired/$VERSION/)"
    else
      echo "  no longer in core but edited locally, kept: $f (move or delete it yourself; it still loads if it's a rule)"
      echo "$h  $f" >> "$TMP"   # stays tracked, so --doctor keeps reporting it until someone acts
    fi
  done < <(man_entries || true)
  merge_settings
  write_manifest "$TMP"; rm -f "$TMP"
  ensure_ignore "$(dirname "$DEST")"
  esm_notice
  role_context_notice
  settings_notice
  echo "update to $VERSION: $NEW new, $UPD replaced, $KEPT kept with .harness-new, $LOCAL edited locally (core unchanged), $RET retired"
  ;;
doctor)
  [ -f "$MAN" ] || { echo "doctor: not installed (no $MAN)" >&2; exit 2; }
  echo "installed: $(sed -n 's/^version //p' "$MAN") · this core: $VERSION · source: $(sed -n 's/^source //p' "$MAN" | grep . || echo unrecorded)"
  PACKS=$(selected_packs); check_selection "$PACKS"; load_set
  if grep -q '^packs\( \|$\)' "$MAN"; then INST=$(sed -n 's/^packs *//p' "$MAN" | head -1); INST_CMP=$INST
  else INST=all; INST_CMP=$(known_packs); fi   # a pre-packs manifest has no packs line: it installed everything
  echo "  packs: installed ${INST:-none} · project.md ${PACKS:-none}"
  [ "$INST_CMP" = "$PACKS" ] || echo "  packs changed: run install.sh --update"
  ISSUES=0
  while read -r h f; do
    if [ ! -e "$DEST/$f" ]; then echo "  missing: $f"; ISSUES=$((ISSUES+1))
    elif [ "$(hash "$DEST/$f")" != "$h" ]; then echo "  edited locally: $f"; ISSUES=$((ISSUES+1)); fi
    if [ -e "$DEST/$f" ] && ! in_set "$f"; then echo "  left core (edited locally, kept): $f — move or delete it"; ISSUES=$((ISSUES+1)); fi
    if in_set "$f" && [ "$h" != "$(hash "${INSET[$f]}")" ]; then echo "  outdated (core changed): $f"; fi
  done < <(man_entries)
  printf '%s\n' "${!INSET[@]}" | sort | while read -r f; do man_hash "$f" | grep -q . || echo "  new in core, not installed: $f"; done
  find "$DEST" -name '*.harness-new' | sed "s|$DEST/|  unmerged update: |"
  [ "$ISSUES" -eq 0 ] && echo "  manifest: all installed files match"
  role_context_notice doctor
  settings_notice   # seconds, where the self-check below takes minutes: its own `settings:` lines are not printed again
  echo "--- harness-check:"
  # every other FAIL line, then the last 3 lines (a FAIL among those is not printed twice); the exit code is harness-check's
  RC=0; OUT=$(cd "$TARGET" && CLAUDE_PROJECT_DIR="$TARGET" bash "$DEST/scripts/harness-check.sh") || RC=$?
  printf '%s\n' "$OUT" | awk '/^  (FAIL|WARN)  settings: / { next } { l[++n] = $0 } END { for (i = 1; i <= n; i++) if (i > n - 3 || l[i] ~ /^ *FAIL /) print l[i] }'
  exit "$RC"
  ;;
esac
