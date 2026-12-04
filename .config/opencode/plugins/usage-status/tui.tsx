// OpenCode TUI plugin: account usage for the selected model, beside the prompt's footer.
//
//    19% (󰔛2h10m) 36% (󰔛6d22h)          Codex 5-hour and weekly windows
//    $14.25/$450 (󰔛2d0h)                 OpenRouter key's spend against its limit
//
// The same status pi-usage shows in pi's footer, from the same code: lib/usage.ts loads
// pi-usage from pi's install and shares its settings ("pi-usage" in pi's settings.json:
// usageMode, modelProviders) and usage cache. Supports Codex (OpenCode's "openai" with a
// ChatGPT login), GitHub Copilot, Claude, Antigravity ("google") and OpenRouter. Other
// providers, and supported ones without a login, show nothing. Like pi-usage, it never
// writes or refreshes a login.
//
// It refreshes when the model changes and after each turn; the shared cache keeps that
// to about one request a minute per account.
//
// Options (cli.json plugin options, or environment variables):
//   mode     OPENCODE_USAGE_STATUS_MODE      "used" or "left"; default pi's usageMode
//   source   OPENCODE_USAGE_STATUS_SOURCE    pi-usage checkout to load, default pi's
//                                            install in ~/.pi/agent/git

import { Plugin } from "@opencode/plugin/tui"
import { createEffect, createRoot, createSignal, For, on, Show } from "solid-js"
import { findUsageLibrary, loadUsageLibrary, usageStatus, type Credential, type StatusPart } from "./lib/usage.ts"

const turnEnds = ["session.execution.succeeded", "session.execution.interrupted", "session.execution.failed"]

export default Plugin.define({
  id: "dotfiles.usage-status",
  setup(context) {
    const option = (name: string) => {
      const value = process.env[`OPENCODE_USAGE_STATUS_${name.replace(/[A-Z]/g, "_$&").toUpperCase()}`] ?? context.options[name]
      return typeof value === "string" && value ? value : undefined
    }
    const entry = findUsageLibrary(option("source"))
    if (!entry) return
    const mode = option("mode")
    const library = loadUsageLibrary(entry)
    const [status, setStatus] = createSignal<StatusPart[]>()
    let generation = 0
    let disposed = false

    const credentials = async (): Promise<Credential[]> => {
      try {
        const result: unknown = await context.client.credential.list()
        const list = Array.isArray(result) ? result : (result as { data?: unknown })?.data
        return Array.isArray(list) ? list : []
      } catch {
        return []
      }
    }

    const refresh = async () => {
      const id = ++generation
      const model = context.ui.model.current()
      if (!model) return setStatus(undefined)
      try {
        const parts = await usageStatus(await library, model, await credentials(), mode === "left" || mode === "used" ? mode : undefined)
        // A newer refresh, from a model switch or a later turn, wins.
        if (id === generation && !disposed) setStatus(parts)
      } catch {
        if (id === generation && !disposed) setStatus(undefined)
      }
    }

    // Clear the old model's usage at once, then fetch the new one's.
    const stopTracking = createRoot((dispose) => {
      createEffect(on(() => {
        const model = context.ui.model.current()
        return model && `${model.providerID}/${model.modelID}`
      }, () => {
        setStatus(undefined)
        void refresh()
      }))
      return dispose
    })
    const unsubscribes = turnEnds.map((event) => context.data.on(event, () => void refresh()))

    const color = (part: StatusPart) => {
      const theme = context.theme
      if (part.color === "error") return theme.text.feedback.error.base
      if (part.color === "warning") return theme.text.feedback.warning.base
      return theme.text.muted
    }
    context.ui.slot({
      append: "prompt.footer.status",
      render: () => (
        <Show when={status()}>
          {(parts) => (
            <box flexShrink={0}>
              <text wrapMode="none">
                <For each={parts()}>{(part) => <span style={{ fg: color(part) }}>{part.text}</span>}</For>
              </text>
            </box>
          )}
        </Show>
      ),
    })

    return () => {
      disposed = true
      stopTracking()
      for (const unsubscribe of unsubscribes) unsubscribe()
    }
  },
})
