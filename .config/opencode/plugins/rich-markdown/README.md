# rich-markdown (OpenCode TUI plugin)

Draws Markdown in OpenCode's terminal UI the way pi-rich-markdown draws it in pi:

- **Tables** have no borders. Columns are separated by spaces, and a thin rule sits under the header. Copying more than one cell gives the Markdown source of the selected rows under the table's header; a selection inside one cell or down one column copies plain text.
- **Lists** use depth-aware bullets (`•`, `◦`, `▪`, `▫`), outline numerals (`1.`, `a.`, `i.`) in the theme's enumeration colour, and coloured task markers (`✔`, `☐`) without a redundant dash, dimming completed task text.
- **```mermaid blocks** become images, rendered by pi-rich-markdown's own pipeline (beautiful-mermaid, then resvg) in a worker thread. The code shows until the image is ready, and stays if the diagram fails to render.
- **A paragraph made only of `![alt](src)` images** shows the images. `src` may be an absolute path, a `~/` path, a path relative to the session directory, or a `file:`, `http(s):` or `data:` URL. The alt text stays if an image fails to load.
- **Icons**: `:nf-<set>-<name>:` draws a Nerd Font icon by its cheat-sheet name, and `:fa-<name>:` is short for a Font Awesome one (hyphens or underscores). Status icons such as a check or a warning take the theme's success, warning or error colour. The glyph names, the font check and the icon style (`PI_RICH_MARKDOWN_ICON_STYLE`) come from pi-rich-markdown, so icons look the same as in pi. Unknown names stay as text.
- **Badges**: `:badge[label]{color}` draws a coloured pill, with rounded Nerd Font caps when icons work. The colour is a theme role (`success`, `warning`, `error`, `info`, `accent`, `neutral`), a named colour (`red`, `green`, `blue`, `purple`…) or `#hex`; without one it's `neutral`. The label may hold icons.

Icons and badges stay literal inside code spans and after a backslash (`\:fa-github:`). The message text never changes: only the display does, so copying a reply copies the glyphs, and copying a table copies the shortcodes. `RENDERING.md` tells the model about all of this; `opencode.jsonc` lists it under `instructions`.

Images use Kitty graphics, or SIXEL where available, and fall back to Unicode block art. In Rex the plugin forces Kitty, because OpenTUI doesn't detect it there.

## Install

OpenCode loads every directory in `~/.config/opencode/plugins/`. `files.sh` links this one there. Restart the TUI after the first install; after that, edits reload automatically.

For Mermaid, the plugin reuses pi's checkout of pi-rich-markdown (`~/.pi/agent/git/github.com/goulinkh/pi-rich-markdown`), with its installed `node_modules`. Without it, Mermaid blocks keep OpenCode's built-in text diagrams, and the other features still work.

## How it works

OpenCode only lets plugins replace code blocks. Mermaid uses that official hook, `registerCodeBlockRenderer`. Icons and badges use OpenTUI's inline hook, which OpenCode also uses (session ID links, find-in-session): the plugin turns each renderable's hook fields into accessors that run OpenCode's hook first, then its own, and adds the shortcode prefixes to the hook filter. Tables and images patch the prototype of OpenTUI's `MarkdownRenderable` (and `TextTableRenderable`, so the header rule stays on one line), so they rely on OpenTUI internals:

| Method | Why it is patched |
|---|---|
| `resolveTableRenderableOptions` | Borderless columns |
| `fillTable` | Adds the header rule row, keeps the table's source |
| `TextTableRenderable.getSelectedText` | Copies tables as Markdown |
| `TextTableRenderable.resolveSelectionResolution` | Whole rows when a drag starts outside the table |
| `TextTableRenderable.computeRowHeights` | Keeps the rule one row high |
| `rendersCustom`, `resolve` | Shows image-only paragraphs as images |
| `updateList`, `styleText` | Friendly bullets, outline numerals, and task markers |
| `engineOptions`, `inlineHook`, `inlineHookFilter` getters | Composes the icon and badge hook with OpenCode's |

If an OpenCode update renames one of these methods, that patch is skipped. A deeper change inside OpenTUI could still break a feature, so check tables and images after upgrading. The patches were written against OpenCode 2.4.4 (OpenTUI 0.9.12).

## Options

Set options in `~/.config/opencode/cli.json` (a plugin entry with options), or with environment variables, which take precedence:

| Option | Variable `OPENCODE_RICH_MARKDOWN_…` | Default |
|---|---|---|
| `tables` | `TABLES` | `true` |
| `tableRule` | `TABLE_RULE` | `true` |
| `tableGap` | `TABLE_GAP` | `3` |
| `lists` | `LISTS` | `true` |
| `images` | `IMAGES` | `true` |
| `imageRows` | `IMAGE_ROWS` | `24` |
| `mermaid` | `MERMAID` | `true` |
| `diagramRows` | `DIAGRAM_ROWS` | `40` |
| `icons` | `ICONS` | `true` where the terminal has Nerd Font glyphs |
| `badges` | `BADGES` | `true` |
| `badgeStyle` (`round`, `block`) | `BADGE_STYLE` | `round` with icons, otherwise `block` |
| `protocol` (`auto`, `kitty`, `sixel`, `blocks`) | `PROTOCOL` | `kitty` in Rex, otherwise `auto` |
| `piRichMarkdown` (path) | `PI_ROOT` | pi's checkout |

`OPENCODE_RICH_MARKDOWN_PROTOCOL=blocks` draws images as text, which helps when checking layout in a terminal that can't show images.

## Develop

Bun resolves the plugin's `@opentui/core` imports to OpenCode's own copy only for local files imported with their `.ts` extension, so keep relative imports as `./x.ts`. To type-check, copy the directory into a scratch project that has `@opentui/core@0.9.12`, `@opencode/plugin@2.4.4` and `@types/bun` installed, then run `tsc` with `allowImportingTsExtensions`. Copy it rather than symlink it, so Bun doesn't load a second copy of OpenTUI.
