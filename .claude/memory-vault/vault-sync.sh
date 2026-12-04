#!/usr/bin/env bash
# Sync Claude Code's memory across machines through one private git repository, the vault.
# OpenCode shares that memory through the opencode-claude-memory plugin.
#
#   vault-sync.sh [sync]        link, commit, rebase onto the remote, push, link again (default)
#   vault-sync.sh link [dir]    link memory folders into the vault; no git, no network
#   vault-sync.sh kick [dir]    link, then start a background sync and return at once (hooks)
#   vault-sync.sh status        print the last result and any pending conflict
# `dir` is a session's working folder: its project is linked even before Claude Code has
# created a folder for it. `kick` without one reads it from a Claude Code hook's JSON input.
#
# Claude Code keeps each project's memory in ~/.claude/projects/<name>/memory/, where <name>
# is the project's path (its git repository's root, worktrees resolved to the main checkout)
# with every character other than a letter or digit turned into "-". The same repository
# sits at different paths on different machines, so the vault stores each project under
# projects/<key>/ and every memory/ folder becomes a symlink to it:
#   git-<remote>  a git repository, named after its origin remote (any remote if there's no
#                 origin): github.com:me/x.git and https://github.com/me/x are both
#                 git-github.com-me-x, lp:x is git-git.launchpad.net-x. Every checkout and
#                 worktree of a repository shares one memory, wherever it is.
#   home          the home folder, when it isn't a repository
#   home-<rest>   another folder inside it: ~/Notes is home-Notes. A top-level symlink in the
#                 home folder that points outside it counts as inside: with
#                 ~/Lab -> /Volumes/D/Lab, /Volumes/D/Lab/x is home-Lab-x too.
#   root-<rest>   anything else: /private/tmp is root-private-tmp
# The folder name is matched back to the folder on disk to tell which applies. A folder that
# no longer exists keeps the link it has, or gets a path-based key.
#
# A memory/ folder that already holds files is merged into the vault first: new files move,
# identical ones are dropped, MEMORY.md lines are combined, and a different file under a
# name the vault already uses is kept as <name>-from-<host>.md with a line in MEMORY.md.
# The same merge moves a project from a path-based key to its git key. Every path-based
# project in the vault also gets a link here, and so does every git checkout under the home
# folder whose repository has memory in the vault, so memory is ready before the first
# session (Claude Code reads it before its SessionStart hooks finish). A checkout elsewhere,
# or cloned since the last sync, is linked when a session opens it, for the next session.
#
# Runs from Claude Code hooks, an OpenCode plugin and a launchd/systemd timer, so it never
# prompts and never force-pushes. Memory files merge by union (see the vault's
# .gitattributes); any other conflict aborts the rebase, keeps the local commit, and leaves
# a note in .git/vault-sync-conflict.
# Bash 3.2 compatible (macOS /bin/bash).
set -uo pipefail

VAULT="${CLAUDE_MEMORY_VAULT:-$HOME/claude-memory-vault}"
PROJECTS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
MODE="${1:-sync}"
SESSION_DIR="${2:-}"
BRANCH="main"
LABEL="com.goulinkh.claude-memory-vault-sync"
UNIT="claude-memory-vault-sync"
export GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=15}"
export GIT_TERMINAL_PROMPT=0
export GIT_EDITOR=true
export LC_ALL=C

if [ ! -d "$VAULT/.git" ]; then
  echo "vault-sync: no vault at $VAULT (run ~/dotfiles/setup-claude-memory.sh)" >&2
  exit 2
fi

GITDIR="$VAULT/.git"
LOCK="$GITDIR/vault-sync.lock"
CONFLICT="$GITDIR/vault-sync-conflict"
STATUS="$GITDIR/vault-sync-status"
LOG="$GITDIR/vault-sync.log"
PAUSED="$GITDIR/vault-sync-paused"
HOST="$(hostname -s 2>/dev/null || hostname)"

# A local reset must not be automatically linked, committed, pushed, or repopulated.
# Remove this marker only when the user authorizes resuming synchronization.
if [ -f "$PAUSED" ] && [ "$MODE" != "status" ]; then
  echo "vault-sync: paused ($PAUSED)"
  exit 0
fi

# Background commits (including the ones rebase re-creates) must not need a signing key.
g() { git -C "$VAULT" -c commit.gpgsign=false "$@"; }
log() {
  local line
  line="$(date -u +%FT%TZ) $*"
  echo "$line"
  echo "$line" >>"$LOG"
}

# --- Project keys -------------------------------------------------------------------------

sanitize() { local s="$1"; printf '%s\n' "${s//[^a-zA-Z0-9]/-}"; }

# The project root Claude Code uses for a folder: the nearest folder upwards that has a .git,
# with a worktree resolved to its main checkout. Paths aren't resolved through symlinks.
project_root() {
  local dir="$1" gitdir common
  while :; do
    if [ -e "$dir/.git" ]; then
      if [ -f "$dir/.git" ] && gitdir="$(sed -n 's/^gitdir: *//p' "$dir/.git")" && [ -n "$gitdir" ]; then
        case "$gitdir" in /*) ;; *) gitdir="$dir/$gitdir" ;; esac
        if [ -f "$gitdir/commondir" ] && common="$(cat "$gitdir/commondir")"; then
          case "$common" in /*) ;; *) common="$gitdir/$common" ;; esac
          common="$(cd "$common" 2>/dev/null && pwd)" || { printf '%s\n' "$dir"; return; }
          case "$common" in */.git) common="${common%/.git}" ;; esac
          printf '%s\n' "$common"
          return
        fi
      fi
      printf '%s\n' "$dir"
      return
    fi
    [ "$dir" = "/" ] || [ -z "$dir" ] && break
    dir="$(dirname "$dir")"
  done
  printf '%s\n' "$1"
}

# The folder a ~/.claude/projects name stands for: walk down from / through folders whose
# sanitized names match, backtracking where "-" is ambiguous. Prints nothing if none exists.
resolve_name() { _resolve "" "$1"; }
_resolve() {
  local dir="$1" rest="$2" entry part
  if [ -z "$rest" ]; then
    printf '%s\n' "${dir:-/}"
    return 0
  fi
  for entry in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
    [ -d "$entry" ] || continue
    part="-$(sanitize "${entry##*/}")"
    if [ "$rest" = "$part" ]; then
      _resolve "$entry" "" && return 0
    elif [ "${rest#"$part"-}" != "$rest" ]; then
      _resolve "$entry" "${rest#"$part"}" && return 0
    fi
  done
  return 1
}

# host/path of a git remote URL, the same for its SSH, HTTPS and lp: forms.
normalize_remote() {
  local url="$1" host path
  url="${url%/}"
  url="${url%.git}"
  case "$url" in
    lp:*) url="git.launchpad.net/${url#lp:}" ;;
    *://*) url="${url#*://}"; url="${url#*@}" ;;
    *:*) url="${url#*@}"; url="${url%%:*}/${url#*:}" ;;
    *) return 1 ;;
  esac
  host="${url%%/*}"
  path="${url#*/}"
  host="$(printf '%s' "${host%%:*}" | tr '[:upper:]' '[:lower:]')"
  printf '%s/%s\n' "$host" "$path"
}

git_key() {
  local root="$1" url
  [ -e "$root/.git" ] || return 1
  url="$(git -C "$root" remote get-url origin 2>/dev/null)" \
    || url="$(git -C "$root" remote 2>/dev/null | head -n 1 | xargs -I{} git -C "$root" remote get-url {} 2>/dev/null)" \
    || return 1
  [ -n "$url" ] || return 1
  url="$(normalize_remote "$url")" || return 1
  printf 'git-%s\n' "${url//[^a-zA-Z0-9._]/-}"
}

# Lines of "<sanitized prefix> <key prefix>" for the home folder and the symlinks in it.
prefixes() {
  local real entry target
  printf '%s home\n' "$(sanitize "$HOME")"
  real="$(cd "$HOME" && pwd -P)"
  [ "$real" = "$HOME" ] || printf '%s home\n' "$(sanitize "$real")"
  for entry in "$HOME"/* "$HOME"/.[!.]*; do
    [ -L "$entry" ] && [ -d "$entry" ] || continue
    target="$(cd "$entry" 2>/dev/null && pwd -P)" || continue
    case "$target/" in "$HOME"/* | "$real"/*) continue ;; esac
    printf '%s home%s\n' "$(sanitize "$target")" "$(sanitize "/${entry##*/}")"
  done
}

# The path-based key for a folder name: the longest matching prefix wins.
path_key() {
  local name="$1" best="" best_key="" prefix key
  while read -r prefix key; do
    [ -n "$prefix" ] || continue
    if [ "$name" = "$prefix" ] || [ "${name#"$prefix"-}" != "$name" ]; then
      [ "${#prefix}" -gt "${#best}" ] && { best="$prefix"; best_key="$key"; }
    fi
  done <<<"$PREFIXES"
  if [ -n "$best" ]; then
    printf '%s%s\n' "$best_key" "${name#"$best"}"
  else
    printf 'root%s\n' "$name"
  fi
}

# The vault key for a folder name in ~/.claude/projects.
key_for() {
  local folder
  if folder="$(resolve_name "$1")" && [ -n "$folder" ] && git_key "$folder"; then
    return 0
  fi
  path_key "$1"
}

# The folder name in ~/.claude/projects that a path-based key stands for on this machine.
name_for() {
  case "$1" in
    home) sanitize "$HOME" ;;
    home-*) printf '%s%s\n' "$(sanitize "$HOME")" "${1#home}" ;;
    root-*) printf '%s\n' "${1#root}" ;;
    *) return 1 ;;
  esac
}

# --- Linking ------------------------------------------------------------------------------

ensure_newline() { [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ] && echo >>"$1"; return 0; }
has_files() { [ -n "$(find "$1" -type f ! -name .DS_Store -print -quit 2>/dev/null)" ]; }

# Move the files of a memory folder into a vault project folder.
merge_into() {
  local src="$1" dest="$2" rel from to base ext n copy
  mkdir -p "$dest"
  # MEMORY.md first, so lines about kept copies follow the combined index.
  (cd "$src" && { [ ! -f MEMORY.md ] || echo ./MEMORY.md; find . -type f ! -name .DS_Store ! -path ./MEMORY.md; }) |
  while IFS= read -r rel; do
    rel="${rel#./}"
    from="$src/$rel"
    to="$dest/$rel"
    if [ ! -e "$to" ]; then
      mkdir -p "$(dirname "$to")" && mv "$from" "$to"
    elif cmp -s "$from" "$to"; then
      rm -f "$from"
    elif [ "$rel" = "MEMORY.md" ]; then
      ensure_newline "$to"
      grep -Fxv -f "$to" "$from" >>"$to"
      rm -f "$from"
    else
      base="${rel%.md}"
      ext=""
      [ "$base" = "$rel" ] || ext=".md"
      n=1
      copy="$base-from-$HOST$ext"
      while [ -e "$dest/$copy" ]; do
        n=$((n + 1))
        copy="$base-from-$HOST-$n$ext"
      done
      mv "$from" "$dest/$copy"
      if [ -n "$ext" ]; then
        ensure_newline "$dest/MEMORY.md"
        echo "- [${base##*/} (other copy)]($copy) — differed from $rel when two memory folders were merged; consolidate them" >>"$dest/MEMORY.md"
      fi
      log "link: kept a differing $rel as $copy"
    fi
  done
}

# Make <memory> a symlink to <target>, merging what a real folder or an older vault folder holds.
link_one() {
  local memory="$1" target="$2" old
  mkdir -p "$target"
  if [ -L "$memory" ]; then
    old="$(readlink "$memory")"
    [ "$old" = "$target" ] && return 0
    case "$old" in
      "$VAULT/projects/"*)
        if [ -d "$old" ] && has_files "$old"; then
          merge_into "$old" "$target"
          log "link: moved projects/${old##*/} into projects/${target##*/}"
        fi
        has_files "$old" || rm -rf "$old"
        ;;
    esac
    rm -f "$memory"
  elif [ -d "$memory" ]; then
    if has_files "$memory"; then
      merge_into "$memory" "$target"
      log "link: merged ${memory#"$PROJECTS"/} into projects/${target##*/}"
    fi
    if has_files "$memory"; then
      log "link: could not empty $memory; left as is"
      return 1
    fi
    rm -rf "$memory"
  elif [ -e "$memory" ]; then
    log "link: $memory is not a folder; left as is"
    return 1
  fi
  ln -s "$target" "$memory"
}

link_all() {
  local dir name key current
  PREFIXES="$(prefixes)"
  mkdir -p "$PROJECTS" "$VAULT/projects"
  # A session's folder gets its project folder now, so its memory is linked before it's read.
  if [ -n "$SESSION_DIR" ] && [ -d "$SESSION_DIR" ]; then
    mkdir -p "$PROJECTS/$(sanitize "$(project_root "$SESSION_DIR")")"
  fi
  for dir in "$PROJECTS"/*/; do
    [ -d "$dir" ] || continue
    dir="${dir%/}"
    key="$(key_for "${dir##*/}")"
    # Never move a git project back to a path-based key, say while its disk is unmounted.
    if [ "${key#git-}" = "$key" ] && [ -L "$dir/memory" ]; then
      current="$(readlink "$dir/memory")"
      case "$current" in "$VAULT/projects/git-"*) mkdir -p "$current"; continue ;; esac
    fi
    link_one "$dir/memory" "$VAULT/projects/$key"
  done
  for dir in "$VAULT/projects"/*/; do
    [ -d "$dir" ] || continue
    key="$(basename "$dir")"
    name="$(name_for "$key")" || continue
    [ -e "$PROJECTS/$name/memory" ] || [ -L "$PROJECTS/$name/memory" ] && continue
    mkdir -p "$PROJECTS/$name" && link_one "$PROJECTS/$name/memory" "$VAULT/projects/$key"
  done
}

# Link git checkouts under the home folder that Claude Code hasn't opened yet but whose
# repository already has memory in the vault, so their first session has it too: Claude Code
# reads memory before its SessionStart hooks finish. Runs with each sync, not from hooks.
link_checkouts() {
  local git_dir root name key
  find -L "$HOME" -maxdepth 5 \( -name node_modules -o -name Library -o -name .cache -o -name .local \
    -o -name .npm -o -name .cargo -o -name .rustup -o -name snap -o -name go -o -name .venv \
    -o -name venv -o -name vendor -o -name .Trash -o -name .claude -o -name .git -type f \) -prune \
    -o -name .git -type d -prune -print 2>/dev/null |
  while IFS= read -r git_dir; do
    root="${git_dir%/.git}"
    name="$(sanitize "$root")"
    [ -e "$PROJECTS/$name/memory" ] || [ -L "$PROJECTS/$name/memory" ] && continue
    key="$(git_key "$root")" || continue
    [ -d "$VAULT/projects/$key" ] && has_files "$VAULT/projects/$key" || continue
    mkdir -p "$PROJECTS/$name" && link_one "$PROJECTS/$name/memory" "$VAULT/projects/$key" \
      && log "link: $root shares projects/$key"
  done
}

# --- Modes --------------------------------------------------------------------------------

case "$MODE" in
  status)
    echo "vault:  $VAULT"
    echo "last:   $(cat "$STATUS" 2>/dev/null || echo 'never synced')"
    echo "ahead:  $(g rev-list --count "origin/$BRANCH..HEAD" 2>/dev/null || echo '?') local commit(s) not pushed"
    [ -f "$CONFLICT" ] && { echo "CONFLICT:"; sed 's/^/  /' "$CONFLICT"; }
    exit 0
    ;;
  link)
    link_all
    exit 0
    ;;
  kick)
    # Claude Code hooks pass the session's folder as JSON on stdin.
    if [ -z "$SESSION_DIR" ] && [ ! -t 0 ]; then
      SESSION_DIR="$(head -c 65536 | tr -d '\n' | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
    fi
    # Hooks must not wait for the network, and Claude Code adds hook output to the
    # conversation: link quietly, then hand the sync to the timer's job.
    link_all >/dev/null 2>&1
    [ -n "${CLAUDE_MEMORY_VAULT_NO_SYNC:-}" ] && exit 0
    case "$(uname -s)" in
      Darwin) launchctl kickstart "gui/$(id -u)/$LABEL" >/dev/null 2>&1 && exit 0 ;;
      Linux) systemctl --user start --no-block "$UNIT.service" >/dev/null 2>&1 && exit 0 ;;
    esac
    nohup bash "$0" sync </dev/null >/dev/null 2>&1 &
    exit 0
    ;;
  sync) ;;
  *)
    echo "usage: vault-sync.sh [sync|link [dir]|kick [dir]|status]" >&2
    exit 64
    ;;
esac

finish() { # finish <exit code> <status message>
  link_all >/dev/null
  link_checkouts >/dev/null
  echo "$(date -u +%FT%TZ) $2" >"$STATUS"
  log "$2"
  exit "$1"
}

# Keep the log small.
if [ -f "$LOG" ] && [ "$(wc -c <"$LOG")" -gt 262144 ]; then
  tail -n 500 "$LOG" >"$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

# One run at a time; mkdir is atomic on macOS and Linux. Break locks older than 10 min.
if ! mkdir "$LOCK" 2>/dev/null; then
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +10 2>/dev/null)" ]; then
    rm -rf "$LOCK"
    mkdir "$LOCK" 2>/dev/null || exit 0
  else
    exit 0
  fi
fi
trap 'rm -rf "$LOCK"' EXIT

in_rebase() { [ -d "$GITDIR/rebase-merge" ] || [ -d "$GITDIR/rebase-apply" ]; }
unmerged() { g diff --name-only --diff-filter=U; }

rebase_onto_remote() {
  g rev-parse -q --verify "refs/remotes/origin/$BRANCH" >/dev/null || return 0 # remote still empty
  if ! g rev-parse -q --verify HEAD >/dev/null; then # nothing local yet: take the remote
    g reset -q "origin/$BRANCH" && g checkout -q -- . 2>/dev/null
    return 0
  fi
  g rebase -q "origin/$BRANCH" >/dev/null 2>&1 && return 0
  # A commit that became empty against the remote is skipped; anything else is a real conflict.
  local rounds=0
  while in_rebase && [ -z "$(unmerged)" ] && [ "$rounds" -lt 100 ]; do
    rounds=$((rounds + 1))
    g rebase --continue >/dev/null 2>&1 || g rebase --skip >/dev/null 2>&1 || break
  done
  if in_rebase; then
    local files
    files="$(unmerged | tr '\n' ' ')"
    g rebase --abort >/dev/null 2>&1
    {
      echo "Another machine changed the same lines in: $files"
      echo "Local work is safe in a local commit. Fix it with:"
      echo "  cd $VAULT && git pull --rebase   # resolve, then: git rebase --continue && git push"
    } >"$CONFLICT"
    return 1
  fi
  return 0
}

g symbolic-ref -q HEAD >/dev/null || finish 2 "error: detached HEAD in $VAULT; check out $BRANCH"
in_rebase && finish 1 "error: a rebase is already in progress in $VAULT; resolve it first"

# 1. Link memory folders (picking up new projects), then commit, named after the projects touched.
link_all
g add -A
if ! g diff --cached --quiet; then
  changed="$(g diff --cached --name-only | sed -n 's#^projects/\([^/]*\)/.*#\1#p' | sort -u)"
  [ -n "$changed" ] || changed="vault files"
  count="$(printf '%s\n' "$changed" | wc -l | tr -d ' ')"
  summary="$(printf '%s\n' "$changed" | head -n 3 | paste -sd, - | sed 's/,/, /g')"
  [ "$count" -gt 3 ] && summary="$summary, +$((count - 3)) more"
  g commit -q -m "sync($HOST): $summary" || finish 2 "error: commit failed"
  log "committed: $summary"
fi

# 2. Fetch, rebase, push. Retry once if another machine pushed in between.
attempt=0
while :; do
  attempt=$((attempt + 1))
  g fetch -q origin 2>>"$LOG" || finish 0 "offline: fetch failed; local commits kept for the next run"
  rebase_onto_remote || finish 1 "conflict: see $CONFLICT"
  rm -f "$CONFLICT"
  g rev-parse -q --verify HEAD >/dev/null || finish 0 "ok: nothing to sync yet"
  ahead="$(g rev-list --count "origin/$BRANCH..HEAD" 2>/dev/null || g rev-list --count HEAD)"
  [ "$ahead" = "0" ] && finish 0 "ok: up to date"
  if g push -q origin "HEAD:refs/heads/$BRANCH" 2>>"$LOG"; then
    finish 0 "ok: pushed $ahead commit(s)"
  fi
  [ "$attempt" -lt 2 ] || finish 0 "offline: push failed; local commits kept for the next run"
done
