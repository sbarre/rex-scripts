#!/usr/bin/env bash
# lib/rex_tests.sh [bash...] — test the rex* scripts with a stub `rex` and `wt`, so no real panes or
# tabs open. By default runs everything under macOS /bin/bash 3.2 and the `bash` on PATH.
# Needs the scripts' own dependencies (jq, git, fd, fzf, bat, glow). Exits 1 if any check fails.
R=$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
W=$(CDPATH= cd -- "$(mktemp -d "${TMPDIR:-/tmp}/rex_tests.XXXXXX")" && pwd)
trap 'rm -rf "$W"' EXIT

# Stubs: rex logs its args, fakes a tab whose tiled layout is a split, and saves new_split requests.
mkdir -p "$W/bin" "$W/home/Documents/Plans" "$W/tmp" "$W/nodeps"
cat > "$W/bin/rex" <<'EOF'
#!/bin/bash
echo "rex $*" >> "$STUB_LOG"
case "$1 $2" in
  "session inspect") echo '{"active_window_id":"w1","windows":[{"window_id":"w1","focused_block_id":"block:other","layers":[{"kind":"tiled","blocks":[{"block_id":"'"$REX_BLOCK"'"}],"layout":{"split":{"split_id":"split:TOP"}}}]}]}' ;;
  "api call") cat > "$STUB_JSON" ;;
esac
EOF
cat > "$W/bin/wt" <<'EOF'
#!/bin/bash
echo "wt $*" >> "$STUB_LOG"; echo '{"path":"/tmp/wt-path"}'
EOF
chmod +x "$W/bin/rex" "$W/bin/wt"
touch "$W/home/.zshrc"  # a clean, quiet interactive shell for the rexpane pane test
# Everything rexfb needs except glow, for the missing-dependency check.
for c in jq fd fzf bat; do ln -s "$(command -v $c)" "$W/nodeps/$c"; done

export PATH="$W/bin:$PATH" HOME="$W/home" TMPDIR="$W/tmp" REX_BLOCK=block:ME STUB_LOG="$W/log" STUB_JSON="$W/json"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_CONFIG_GLOBAL=/dev/null
pass=0 fail=0

check() { local d=$1; shift; if "$@"; then pass=$((pass+1)); else fail=$((fail+1)); echo "  FAIL: $d"; fi; }
reset() { rm -f "$W/log" "$W/json"; }
# run <script> [args...]: run a script under the bash being tested; sets rc, out, err.
# stdin is /dev/null: glow renders a piped stdin instead of its file argument.
run() { reset; "$B" "$@" </dev/null >"$W/out" 2>"$W/err"; rc=$?; out=$(cat "$W/out"); err=$(cat "$W/err"); }
j() { jq -r "$1" "$W/json" 2>/dev/null; }
opened() { [ -e "$W/json" ]; }
closed() { [ ! -e "$W/json" ]; }
logged() { grep -qxF "$1" "$W/log" 2>/dev/null; }

suite() {
  B=$1; echo "== $B ($("$B" -c 'echo $BASH_VERSION'))"
  for f in rexdiff rexfb rexpane rexplans rextree lib/rex.sh; do check "syntax $f" "$B" -n "$R/$f"; done

  # --- rexfb
  cd "$R" || return
  run "$R/rexfb"
  check "rexfb exits 0" [ "$rc" = 0 ]
  check "rexfb anchors on the tab's top split" [ "$(j .anchor_id)" = split:TOP ]
  check "rexfb opens on the right edge" [ "$(j '.direction+"/"+.side')" = horizontal/after ]
  check "rexfb starts in \$PWD" [ "$(j .layout.block.options.cwd)" = "$R" ]
  check "rexfb pane label" [ "$(j .layout.block.label)" = files ]
  check "rexfb pane runs rexfb --browse" [ "$(j '.layout.block.options.command[3:]|join(" ")')" = "$R/lib/rex.sh block:ME $R/rexfb --browse" ]
  run "$R/rexfb" lib
  check "rexfb resolves a relative dir" [ "$(j .layout.block.options.cwd)" = "$R/lib" ]
  reset; (cd "$R" && CDPATH=/usr "$B" "$R/rexfb" lib </dev/null >/dev/null 2>&1)
  check "rexfb with CDPATH set still uses ./lib" [ "$(j .layout.block.options.cwd)" = "$R/lib" ]
  reset; (cd /tmp && CDPATH="$R" "$B" "$R/rexfb" lib </dev/null >/dev/null 2>&1); rc=$?
  check "rexfb doesn't find dirs through CDPATH" [ "$rc" = 1 ]
  run "$R/rexfb" /nope
  check "rexfb rejects a missing dir" [ "$rc" = 1 ]
  check "rexfb says why" [ "$err" = "rexfb: not a directory: /nope" ]
  check "rexfb opens no pane for a missing dir" closed
  run "$R/rexfb" "$R/README.md"
  check "rexfb rejects a file" [ "$rc" = 1 ]
  reset; REX_BLOCK= "$B" "$R/rexfb" </dev/null >/dev/null 2>"$W/err"
  check "rexfb refuses to run outside Rex" grep -q 'not running inside a Rex pane' "$W/err"
  reset; PATH="$W/bin:$W/nodeps:/usr/bin:/bin" "$B" "$R/rexfb" </dev/null >/dev/null 2>"$W/err"
  check "rexfb reports a missing dependency" grep -q 'missing required commands: glow' "$W/err"
  check "rexfb opens no pane without its dependencies" closed
  run "$R/rexfb" --preview README.md
  check "rexfb previews markdown with glow" grep -q 'rex-scripts' "$W/out"
  run "$R/rexfb" --preview rexpane
  check "rexfb previews other files with bat" grep -q 'rexpane' "$W/out"
  reset; FZF_DEFAULT_OPTS=--filter=rex_tests "$B" "$R/rexfb" --browse </dev/null >"$W/out" 2>/dev/null
  check "rexfb --browse lists files with fd and fzf" [ "$(cat "$W/out")" = lib/rex_tests.sh ]

  # --- rexplans
  run "$R/rexplans"
  check "rexplans browses ~/Documents/Plans" [ "$(j .layout.block.options.cwd)" = "$HOME/Documents/Plans" ]

  # --- rexpane
  run "$R/rexpane" bottom 'echo hi | tr a-z A-Z'
  check "rexpane bottom edge" [ "$(j '.direction+"/"+.side')" = vertical/after ]
  check "rexpane label is the command name" [ "$(j .layout.block.label)" = echo ]
  check "rexpane passes one argument as a command line" [ "$(j '.layout.block.options.command[5:]|join("|")')" = "${SHELL:-zsh}|+m|-ic|echo hi | tr a-z A-Z" ]
  # Run the pane's side for real (stub rex), as if the new pane has focus, so it hands focus back.
  reset; out=$(cd "$R" && REX_BLOCK=block:other "$B" -c 'source "$0" && rex_run_then_refocus "$@"' \
    lib/rex.sh block:ME "${SHELL:-zsh}" +m -ic 'echo hi | tr a-z A-Z' </dev/null 2>/dev/null)
  check "the pane runs the command line" [ "$out" = HI ]
  check "the pane refocuses its opener when done" logged 'rex focus -s block:other block:ME'
  run "$R/rexpane" right printf '%s\n' 'a b' "it's"
  check "rexpane label ignores the args" [ "$(j .layout.block.label)" = printf ]
  check "rexpane quotes several arguments one by one" [ "$("${SHELL:-zsh}" -c "$(j '.layout.block.options.command[-1]')")" = "a b
it's" ]
  run "$R/rexpane" top --keep-open ls -la
  check "rexpane --keep-open after the edge" [ "$(j '.layout.block.options.command[5]')" = rex_hold ]
  check "rexpane top edge" [ "$(j '.direction+"/"+.side')" = vertical/before ]
  run "$R/rexpane" --keep-open left ls
  check "rexpane --keep-open before the edge" [ "$(j '.layout.block.options.command[5]')" = rex_hold ]
  check "rexpane left edge" [ "$(j '.direction+"/"+.side')" = horizontal/before ]
  run "$R/rexpane" left;        check "rexpane needs a command" [ "$rc" = 2 ]
  run "$R/rexpane";             check "rexpane needs an edge" [ "$rc" = 2 ]
  run "$R/rexpane" middle ls;   check "rexpane rejects an unknown edge" [ "$rc" = 2 ]

  # --- rexdiff, in a throwaway repo
  T=$W/repo; rm -rf "$T"; mkdir "$T"; cd "$T" || return
  git init -q -b main; git commit -q --allow-empty -m init; echo a > f; git add f; git commit -qm f
  run "$R/rexdiff"
  check "rexdiff on a clean main says so" [ "$out" = "rexdiff: no uncommitted changes on main" ]
  check "rexdiff opens no pane when clean" closed
  echo new > untracked.txt; echo b > staged; git add staged; echo c >> f
  run "$R/rexdiff"
  check "rexdiff opens a pane for local changes" opened
  check "rexdiff diffs against HEAD" [ "$(j '.layout.block.options.command[-1]')" = HEAD ]
  check "rexdiff leaves staging alone" [ "$(git diff --cached --name-only)" = staged ]
  check "rexdiff leaves untracked files untracked" [ "$(git ls-files --others --exclude-standard)" = untracked.txt ]
  idx=$(j '.layout.block.options.command[]' | sed -n 's/^GIT_INDEX_FILE=//p')
  check "rexdiff hands its temp index to the pane" [ -f "$idx" ]
  diff=$(eval "GIT_PAGER=cat $(j '.layout.block.options.command[5:]|@sh')" 2>&1)
  check "the pane's diff includes untracked files" grep -q 'untracked.txt' <<<"$diff"
  check "the pane's diff includes staged changes" grep -q 'staged' <<<"$diff"
  check "the pane's diff includes unstaged changes" grep -q '^+c' <<<"$diff"
  check "the pane deletes the temp index" [ ! -e "$idx" ]
  git reset -q --hard; rm untracked.txt; git switch -qc feat; echo z > z; git add z; git commit -qm z
  run "$R/rexdiff"
  check "rexdiff on a clean branch diffs main...HEAD" [ "$(j '.layout.block.options.command[-1]')" = main...HEAD ]
  rm -f "$(j '.layout.block.options.command[]' | sed -n 's/^GIT_INDEX_FILE=//p')"  # the stub pane never runs to delete it
  run "$R/rexdiff" --staged
  check "rexdiff says when there are no differences" [ "$out" = "rexdiff: no differences for git diff --staged" ]
  run "$R/rexdiff" nosuchref
  check "rexdiff passes on git errors" [ "$rc" -gt 1 ]
  cd /tmp || return; run "$R/rexdiff"
  check "rexdiff needs a git repo" [ "$err" = "rexdiff: not in a git repository" ]
  left=$(ls "$TMPDIR" | grep rexdiff-index)
  check "rexdiff leaves no temp index behind ($left)" [ -z "$left" ]

  # --- rextree
  cd "$T" || return
  run "$R/rextree" brand-new
  check "rextree creates a new branch" logged 'wt switch --create --no-cd --format json brand-new'
  check "rextree opens a tab in the worktree" logged 'rex window new -s block:ME -c /tmp/wt-path brand-new'
  run "$R/rextree" main
  check "rextree reuses an existing branch" logged 'wt switch --no-cd --format json main'
  run "$R/rextree";             check "rextree needs a branch" [ "$rc" = 2 ]

  # --- lib helpers
  cd "$R" || return
  out=$("$B" -c 'set -euo pipefail; source lib/rex.sh; rex_require_deps git /bin/ls; echo fine' 2>&1)
  check "rex_require_deps passes commands and paths" [ "$out" = fine ]
  out=$("$B" -c 'set -euo pipefail; source lib/rex.sh; rex_require_deps git nope1 /no/such; echo reached' 2>&1)
  check "rex_require_deps lists every missing dep and exits" [ "$out" = "bash: missing required commands: nope1 /no/such" ]
  mkdir -p "$W/dir with space"
  out=$(cd "$W" && "$B" -c 'set -euo pipefail; source "$0"; d=$(rex_resolve_dir "dir with space"); echo "$d"' "$R/lib/rex.sh" 2>&1)
  check "rex_resolve_dir handles spaces" [ "$out" = "$W/dir with space" ]
  out=$("$B" -c 'set -euo pipefail; source "$0"; d=$(rex_resolve_dir /nope); echo reached' "$R/lib/rex.sh" 2>&1)
  check "rex_resolve_dir stops a set -e script" [ "$out" = "rex.sh: not a directory: /nope" ]
}

if [ $# -eq 0 ]; then
  set -- /bin/bash
  [ "$(command -v bash)" = /bin/bash ] || set -- /bin/bash "$(command -v bash)"
fi
for b in "$@"; do suite "$b"; done
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
