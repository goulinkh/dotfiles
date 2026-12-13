# dotfiles

Personal configuration and machine bootstrap for macOS, Ubuntu, and Arch
(including [Omarchy](https://omarchy.org)).

## Setup

```sh
git clone https://github.com/goulinkh/dotfiles.git ~/dotfiles
~/dotfiles/install.sh
```

The installer links configuration into your home directory, backs up existing
files as `*.bak`, and runs the setup scripts. Open a new terminal to finish
shell initialization.

## Updates

```sh
dotsync    # pull changes, re-link configuration, and update installed tooling
dotpkg     # install packages for this OS
```

## Making changes

Edit the configuration files directly; they are the source of truth for
settings, plugins, and defaults. [files.sh](files.sh) controls which paths are
linked, and [packages/](packages/) contains package installation and update
logic. Keep tool inventories and configuration details in those files rather
than duplicating them here. [agent-models.txt](agent-models.txt) sets the
models pi, omp and OpenCode use. OpenCode's setup is described in
[.config/opencode/README.md](.config/opencode/README.md).

## Omarchy

On Omarchy, the installer leaves Omarchy's own terminal configs alone (its
theme switcher rewrites them) and loads
[.config/hypr/bindings.lua](.config/hypr/bindings.lua) for personal Hyprland
keybindings. [setup-hypr.sh](setup-hypr.sh) writes a small loader to
`~/.config/hypr/bindings.lua` instead of a symlink, so Hyprland keeps working
when the repo is missing or mid-pull; run it (or `dotsync`) after editing the
bindings to reload Hyprland. [packages/omarchy.sh](packages/omarchy.sh) installs the desktop
apps. System packages are upgraded by `omarchy-update`, not `dotsync`.

## Local settings

Keep secrets, credentials, and machine-specific overrides out of version
control. Use `~/.zsh.local` for local shell settings; the repository's
[.zsh.local](.zsh.local) is only a template. Put project-specific editor and
toolchain paths in workspace settings.
