# claude-memory-vault

Claude Code's memory, shared by every machine. OpenCode reads and writes the same memory
through [opencode-claude-memory](https://github.com/kuitos/opencode-claude-memory).

## Layout

```
projects/<key>/            one project's memory folder
  MEMORY.md                the index: one line per memory file
  <name>.md                one memory, with name/description/type frontmatter
```

Claude Code keeps each project's memory in `~/.claude/projects/<name>/memory/`, where
`<name>` is the project's path (its git repository's root) with every character other than
a letter or digit turned into `-`. The same repository sits at different paths on different
machines, so this repository stores projects under keys that don't depend on the path:

| Key | Project |
|---|---|
| `git-<remote>` | a git repository, named after its origin remote: `git@github.com:me/x.git` and `https://github.com/me/x` are both `git-github.com-me-x`. Every checkout and worktree shares it. |
| `home` | the home folder, when it isn't a repository |
| `home-<rest>` | another folder inside it: `~/Notes` is `home-Notes` |
| `root-<rest>` | anything else: `/private/tmp` is `root-private-tmp` |

A top-level symlink in the home folder that points elsewhere counts as inside it: with
`~/Lab -> /Volumes/Disk1/Lab`, `/Volumes/Disk1/Lab/Notes` is also `home-Lab-Notes`.

## Sync

Each machine links its `~/.claude/projects/*/memory` folders here, along with the git
checkouts under its home folder whose repository has memory here, then commits and pushes
in the background: when a Claude Code or OpenCode session starts and ends, and every 15
minutes. Memory files merge by union, so edits from two machines combine; any other
conflict stops syncing on that machine until it is resolved, and nothing is force-pushed.

The script is `~/.claude/memory-vault/vault-sync.sh` in `goulinkh/dotfiles`:

- `vault-sync.sh` syncs now; `vault-sync.sh status` shows the last result.
- Logs: `.git/vault-sync.log`.

## Setup

`dotsync` (or `~/dotfiles/setup-claude-memory.sh`) clones this repository to
`~/claude-memory-vault`, links the memory folders, and installs the sync timer.
