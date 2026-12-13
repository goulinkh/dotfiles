-- Personal Hyprland keybindings on Omarchy, loaded after Omarchy's defaults.
-- Linked to ~/.config/hypr/bindings.lua by install.sh and sync.sh (Omarchy only).
-- See current bindings and descriptions:
--   omarchy menu keybindings --print
--
-- o.bind adds a binding, o.rebind replaces a default, hl.unbind drops one.
-- With focus, the key brings an open window of the app forward (a regex on its
-- class or title) instead of starting a second one.

-- Music: Spotifast, the native Spotify client (packages/omarchy.sh), instead
-- of the Spotify web app.
o.rebind("SUPER + SHIFT + M", "Music", { launch = "spotifast", focus = "^spotifast$" })

-- Email: Thunderbird instead of the HEY web app.
o.rebind("SUPER + SHIFT + E", "Email", { launch = "thunderbird", focus = "^thunderbird$" })
o.rebind("SUPER + SHIFT + ALT + E", "New email", { launch = "thunderbird -compose" })
