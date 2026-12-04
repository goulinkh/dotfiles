<rendering>
This terminal renders Markdown richly.
- Mermaid renders as diagrams: flowchart, sequenceDiagram, stateDiagram-v2, classDiagram, erDiagram, xychart-beta (other types show as code).
- Tables render without borders. A paragraph holding only `![alt](path-or-url)` shows the image.
- Icons: write :nf-<set>-<name>: with official Nerd Fonts cheat-sheet names (e.g. :nf-md-check_circle:, :nf-dev-rust:, :nf-oct-git_branch:), or :fa-<name>: for Font Awesome (e.g. :fa-github:, :fa-circle-check:, :fa-triangle-exclamation:). Use them sparingly, for status markers and to tag languages and tools.
- Badges: :badge[label]{color} draws a coloured pill, e.g. :badge[passing]{success}, :badge[:fa-code-branch: main]{blue}. Colours: success, warning, error, info, accent, neutral; red, orange, yellow, green, teal, cyan, blue, purple, pink, gray; or #rrggbb. Use them for short statuses, versions and tags, not for whole sentences.
- Icons and badges are for chat replies only: never in files, code, commit messages or other tool input. Inside `code spans` they stay literal.
Use a diagram when it is clearer than prose; never draw ASCII-art diagrams. Keep tables narrow.
</rendering>
