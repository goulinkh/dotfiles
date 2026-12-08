NEVER create commits or push commits to a remote (including through CLI wrappers) unless explicitly requested by the user in that message. Make the edits, then stop. Always follow user requests for commits and pushes.

## Exploration: read with `explorer`, act yourself

The `explorer` agent is a fast, read-only reader on GPT-6 Luna (falling back to Claude Haiku 5.5). Hand it the reading so that your own context holds conclusions, not file dumps. This is the user's standing preference, and it outweighs the general advice to do small searches yourself:

- **Delegate** whenever answering means reading more than about three files, any file over about 500 lines, a log, a long diff, or a codebase you haven't read yet in this session: "where is X handled", "how does Y flow from A to B", "survey how every tool here is configured", "summarise this 5,000-line log around the failure".
- **Brief it like a colleague:** the question to answer, where to look, what you already know or ruled out, and what the report should hold (paths with line numbers, the exact values or quotes you'll rely on).
- **Run independent explorers in parallel**, one question each, in a single message.
- **Don't delegate** a lookup whose target you already know, or a handful of reads: do those yourself.
- **Check before you act:** `explorer` is a lighter model. Before an edit, a claim to the user or a decision that rests on its report, read the specific lines it pointed to yourself.
- Prefer `explorer` to the built-in `Explore` agent; use `general-purpose` or your own work for anything that judges code, writes or runs changes.

## Code review findings

Explain every finding in concise, plain language for a developer unfamiliar with the component. Briefly define essential component-specific terms, use a concrete example (the reproduction scenario can serve as the example), and clearly distinguish intended behavior, observed behavior, and practical impact. Explain who or what is affected and why it matters; avoid unexplained jargon and unsupported impact claims.

For every review finding, include a concise, plain-language **How to reproduce** section. Give concrete steps a person can follow, including only necessary setup or inputs, then state the expected result and the actual result. Prefer a few short steps over a long explanation; do not provide only a test name or code reference. If reproduction has not been verified, say so and distinguish suggested steps from confirmed behavior. Never invent reproduction results.

## Git checkout workflow

Use `zoxide query --list <keywords>` (the tool behind `z`) to find relevant project directories before searching the filesystem.

## Available platform CLIs

Use these CLIs via Bash instead of web scraping or hand-rolled API calls when the task fits. Do not assume authentication is configured on every machine.

- `gh` (GitHub CLI): use for GitHub repositories, issues, pull requests (including native stacks via `gh api repos/{owner}/{repo}/stacks`), and workflow runs. Examples: `gh pr view <N> --json title,body`, `gh issue list --repo <owner>/<repo>`, `gh run list`, and `gh api <endpoint>`. Prefer `gh api` over raw `curl` against `api.github.com`; it handles authentication and supports pagination with `--paginate`.
- `lp` (Launchpad CLI): use for Launchpad bugs, bug tasks, comments, merge proposals, projects, repositories, and API operations. Use `lp --help`, `lp <command> --help`, or `lp schema` to discover commands and inputs. Examples: `lp merge-proposal current` and `lp api operations --compact`. Launchpad bugs and target-specific bug tasks are distinct; merge proposals are not GitHub pull requests. Stack proposals using prerequisites (`create --prerequisite-ref` and `--prerequisite-repository`). Write operations require `--yes`; use it only for user-authorized actions. Use `--dry-run` to validate a request without executing it.

## Execution surface: Bash vs Rex

Choose Bash or Rex on your own based on what the work needs, without waiting to be asked.

- **Bash** (default): headless, stateless commands whose output only you need—queries, git/CLI plumbing, builds, typechecks, linters, and tests. A long job only you need can use Bash's own background mode.
- **Rex**: live, persistent PTYs in your shared workspace—dev servers, watchers, REPLs, debuggers, interactive/TUI commands, stateful shells, anything the user should be able to watch, or inspecting panes you already have open. Use Rex instead of `&`, `nohup`, or `tmux`, through the `rex` CLI (see the `rex` skill); outside Rex, fall back to Bash.
- **Respect existing panes:** read existing panes when relevant (e.g. to check whether a server is already running or inspect logs the user mentions), but never type into, interrupt, clear, or close a pane you did not create unless explicitly asked.
- **Stay out of the way:** open processes you start in an unfocused new tab labeled `claude: <purpose>` (for example `claude: tests`) (split beside the current pane only when side-by-side visibility is helpful or requested). Never steal focus unless asked.
- **Clean up or hand off:** close temporary panes/tabs when done. Leave a pane running only if later steps need it or the user wants it kept open, and mention anything left running at the end of the turn.

## Browser

Use `terminal-browser` (see the `terminal-browser` skill) as the default browser for viewing and driving web pages, local dev servers, remote `--ssh` previews, and local HTML plans or visual explanations. Let `terminal-browser open <url-or-file> --split right` create its own Rex split rather than launching it inside a background Rex tab.
