# lib/rex.sh — shared Rex helpers for the rex* scripts.
# Source it from a script with:  source "$(dirname "${BASH_SOURCE[0]}")/lib/rex.sh"
# Keep this and the scripts compatible with macOS /bin/bash 3.2, which `env bash` often finds.
# Under set -u, bash 3.2 fails on an empty array, so expand any that may be empty as ${a[@]+"${a[@]}"}.

# cd prints the path when it finds a directory through CDPATH, so clear CDPATH in any $(cd ... && pwd).
_rex_lib=$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/rex.sh

# rex_require_deps <dep...>: exit unless every dep is installed. A dep is a command name on PATH
# or a path to an executable.
rex_require_deps() {
  local dep missing=()
  for dep in "$@"; do
    if [[ $dep == */* ]]; then
      [[ -x $dep ]] || missing+=("$dep")
    else
      command -v "$dep" >/dev/null 2>&1 || missing+=("$dep")
    fi
  done
  [[ ${#missing[@]} -eq 0 ]] || { echo "${0##*/}: missing required commands: ${missing[*]}" >&2; exit 1; }
}

# rex_require: exit unless running inside a Rex pane, with rex and jq installed.
rex_require() {
  [[ -n ${REX_BLOCK:-} ]] || { echo "${0##*/}: not running inside a Rex pane" >&2; exit 1; }
  rex_require_deps rex jq
}

# rex_resolve_dir <dir>: print the absolute path of <dir>, or exit if it isn't a directory.
# Call it as dir=$(rex_resolve_dir ...) under set -e, because the exit only ends the $(...) subshell.
rex_resolve_dir() {
  [[ -d $1 ]] || { echo "${0##*/}: not a directory: $1" >&2; exit 1; }
  (CDPATH= cd -- "$1" && pwd)
}

# rex_pinned_pane <top|bottom|left|right> <dir> <label> <command...>: run a command in a
# pane along that whole edge of the current Rex tab (full height or full width), starting in <dir>.
# When the command ends, focus returns to the pane that opened it (see rex_run_then_refocus).
# The command runs in a bash that has sourced this file, so it may be one of these functions (e.g. rex_hold).
rex_pinned_pane() {
  local edge=$1 dir=$2 label=$3 direction side anchor; shift 3
  case $edge in
    left)   direction=horizontal side=before ;;
    right)  direction=horizontal side=after ;;
    top)    direction=vertical   side=before ;;
    bottom) direction=vertical   side=after ;;
    *) echo "${0##*/}: rex_pinned_pane: edge must be top, bottom, left or right, not '$edge'" >&2; return 2 ;;
  esac
  # Anchor on the tab's top-level split so the new pane spans the whole edge;
  # a tab with a single pane has no split, so anchor that pane instead.
  anchor=$(rex session inspect "$REX_BLOCK" --json | jq -r --arg b "$REX_BLOCK" '
    [.windows[] | select(any(.layers[].blocks[]; .block_id == $b))
     | .layers[] | select(.kind == "tiled") | .layout | .split.split_id // .block_id][0] // empty')
  [[ -n $anchor ]] || { echo "${0##*/}: couldn't find this pane's tab" >&2; return 1; }

  jq -n --arg a "$anchor" --arg d "$direction" --arg s "$side" --arg cwd "$dir" --arg label "$label" '{
    anchor_id: $a, direction: $d, side: $s, focus: true,
    layout: {block: {flavor: "com.superlogical.terminal.shell", label: $label,
      options: {command: $ARGS.positional, cwd: $cwd, interactive: true}}}}' --args -- \
      bash -c 'source "$0" && rex_run_then_refocus "$@"' "$_rex_lib" "$REX_BLOCK" "$@" |
    rex api call -s "$REX_BLOCK" session.new_split - >/dev/null
}

# rex_right <dir> <label> <command...>: rex_pinned_pane along the right edge.
rex_right() { rex_pinned_pane right "$@"; }

# rex_run_then_refocus <block> <command...>: run a command, then focus <block> again, but only
# if this pane still has focus (the user quit it rather than moving elsewhere). Runs inside the new pane.
rex_run_then_refocus() {
  local back=$1 rc=0; shift
  "$@" || rc=$?
  if rex session inspect "$REX_BLOCK" --json 2>/dev/null | jq -e --arg me "$REX_BLOCK" \
       '.active_window_id as $w | any(.windows[]; .window_id == $w and .focused_block_id == $me)' >/dev/null; then
    rex focus -s "$REX_BLOCK" "$back" >/dev/null 2>&1 || true
  fi
  return "$rc"
}

# rex_hold <command...>: run a command, then keep the pane open until Esc is pressed.
rex_hold() {
  local rc=0 key; "$@" || rc=$?
  printf '\n\e[2m[exited with status %d, press Esc to close]\e[0m' "$rc"
  while IFS= read -rsn1 key </dev/tty && [[ $key != $'\e' ]]; do :; done
  return "$rc"
}
