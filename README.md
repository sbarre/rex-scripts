# rex-scripts

Small bash helpers for the [Rex terminal multiplexer](https://www.superlogical.com/rex). Each one opens something in the current Rex tab, such as a diff, a file browser, any command, or a new worktree, so you don't have to split and arrange panes by hand.

They only work from inside a Rex pane (they need `$REX_BLOCK`), and they exit with an error anywhere else.

## Installation

Clone the repo, then add the folder to your `PATH`:

```sh
git clone https://github.com/sbarre/rex-scripts.git ~/.rex-scripts
echo 'export PATH="$HOME/.rex-scripts:$PATH"' >> ~/.zshrc
```

Open a new shell (or `source ~/.zshrc`). Keep the scripts and `lib/` together, because every script loads `lib/rex.sh` from its own folder.

### Requirements

- `rex` (the Rex CLI) and `jq`, for every script
- `git`, for `rexdiff` and `rextree`
- [`wt`](https://github.com/max-sixty/worktrunk) (Worktrunk), for `rextree`
- `fd`, `fzf`, `bat` and `glow`, for `rexfb` and `rexplans`

## The scripts

### `rexdiff [git diff args...]`

Shows a `git diff` in a full-height pane on the right edge of the tab.

- With no arguments, it shows uncommitted changes against `HEAD`. If there are none, it shows this branch's changes since it left the default branch (`main...HEAD`).
- Any arguments go straight to `git diff`: `rexdiff --staged`, `rexdiff main`, `rexdiff HEAD~3 -- src/`.
- Untracked files show up as new files. Your staging area isn't changed, because the script works on a temporary copy of the index.
- If there's nothing to show, it says so and doesn't open a pane.

### `rexfb [dir]`

Opens a file browser on `dir` (default: the current directory) in a full-height pane on the right edge. It's an `fzf` list of files, with a preview in the top 60%: `glow` for markdown, `bat` for everything else. Enter opens the file fullscreen in the same viewer, and quitting the viewer takes you back to the list.

### `rexplans`

Shortcut for `rexfb ~/Documents/Plans`.

### `rexpane [--keep-open] <top|bottom|left|right> <command...>`

Runs any command in a pane along that whole edge of the tab, starting in the current directory.

```sh
rexpane left nano /etc/fstab
rexpane bottom 'ls | wc -l'       # one argument is run as a shell command line
rexpane --keep-open right make test
```

- The command runs in an interactive `$SHELL`, so aliases and functions from your `.zshrc` work.
- `--keep-open` keeps the pane open after the command ends, with its exit status shown, until you press Esc.

### `rextree <branch>`

Opens a new Rex tab in the branch's git worktree. If the worktree doesn't exist, it creates it with `wt`. If the branch doesn't exist locally or on a remote, it creates the branch too.

## How the panes behave

Panes from `rexdiff`, `rexfb`, `rexplans` and `rexpane` span the whole edge of the tab (full height or full width), whatever splits already exist. They take focus when they open. When you quit them, focus goes back to the pane you started from, unless you've already moved focus somewhere else.

## `lib/rex.sh`

These are the shared helpers the scripts source. You can use them in your own scripts too:

| Function | What it does |
|---|---|
| `rex_require` | Exits unless running inside a Rex pane, with `rex` and `jq` installed |
| `rex_require_deps <dep...>` | Exits unless every dep (a command name or a path to an executable) is installed, and lists the missing ones |
| `rex_resolve_dir <dir>` | Prints the absolute path of a directory, or exits if it isn't one. Safe when `CDPATH` is set |
| `rex_pinned_pane <edge> <dir> <label> <command...>` | Runs a command in a pane along a whole edge of the tab |
| `rex_right <dir> <label> <command...>` | `rex_pinned_pane` on the right edge |
| `rex_hold <command...>` | Runs a command, then waits for Esc before the pane closes |

## Tests

```sh
lib/rex_tests.sh
```

Runs every script against a stub `rex` and `wt`, so no panes or tabs open, under both macOS `/bin/bash` 3.2 and the `bash` on your `PATH`. Pass bash paths as arguments to choose others.
