# pi-wiki-vault

Pi's long-term memory, written by [pi-memory](https://github.com/jayzeng/pi-memory) and synced
across machines with git. Files are plain Markdown; edit them by hand when needed.

## Layout

```
memory/                    pi-memory's folder; ~/.pi/agent/memory is a symlink to it
  MEMORY.md                curated long-term memory: decisions, preferences, gotchas
  SCRATCHPAD.md            checklist of things to come back to
  daily/<YYYY-MM-DD>.md    append-only daily logs
  recovery/<id>.json       payloads that memory_restore uses to undo memory_forget
```

Memory is shared by every project; entries name their project with a `#<project>` tag.

## Sync

The `memory-vault` Pi extension (in `goulinkh/dotfiles`) commits and pushes in the background
(session start, 30 seconds after work settles, and shutdown), and a timer runs the same script every
15 minutes: `~/.pi/agent/extensions/memory-vault/vault-sync.sh`. Memory files merge by union, so
lines that two machines add to the same file are both kept. Any other conflict stops the sync with
a notice in Pi; nothing is force-pushed. After a pull, the script re-indexes the memory with qmd so
`memory_search` finds notes from other machines.

- `/vault-sync` in Pi syncs now; `/vault-sync status` shows the last result.
- Logs: `.git/vault-sync.log`.

The qmd search index (`~/.cache/qmd/`) is per machine and never synced.

## New machine

`dotsync` (or `~/dotfiles/setup-pi-memory.sh`) clones this repository, links `~/.pi/agent/memory`
to `memory/`, and installs the sync timer.
