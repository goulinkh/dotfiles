# Compact pi status line

Load after `better-claude-code-ui`. Keep pi-usage before the UI package when using its `inlineFooter` placement.

The footer shows the model, context usage, and turn count on the left, with account usage aligned to the right. Project paths, Git status, and branch names are omitted because the multiplexer already shows them.

```text
gemini-4-neon · ctx 12%/256k · 3 turns                     70% (󰔛5d1h)
```

Context is muted below 65% used, warning-colored at 65%, and error-colored at 85%. Turns are muted below 10, warning-colored at 10, and error-colored at 15 (session-length reminders, not failures).

## Checks

With Node 22.18 or newer:

```bash
npm test
```

Run `/reload` after editing this extension.
