// Loads pi-usage and fetches the status for OpenCode's selected model.
//
// pi-usage (github.com/goulinkh/pi-usage) is the pi extension that shows the same
// status in pi's footer. Its src/usage/standalone.ts entry imports nothing from pi,
// so this loads it straight from pi's install and shares its settings and usage
// cache: pi and OpenCode send one usage request per account between them.

import { existsSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"
import { pathToFileURL } from "node:url"

export type StatusColor = "muted" | "warning" | "error"
export type StatusPart = { text: string; color?: StatusColor }

type Snapshot = object
type UsageLibrary = {
  MissingAuthError: new (...args: never[]) => Error
  getUsage: (
    model: { provider: string; id: string },
    modelProviders?: Record<string, string>,
    resolveApiKey?: (provider: string) => Promise<string | undefined>,
  ) => Promise<Snapshot | null>
  loadApiKey: (provider: string) => Promise<string | undefined>
  loadUsagePreferences: () => Promise<{ usageMode: "left" | "used"; modelProviders: Record<string, string> }>
  formatStatusParts: (usage: Snapshot, mode: "left" | "used") => StatusPart[]
  unavailableStatusParts: () => StatusPart[]
}

// One stored OpenCode login, as `opencode auth export` prints it.
export type Credential = { integrationID: string; active?: boolean; value?: { type?: string; key?: unknown } }

const agentDir = () => process.env.PI_CODING_AGENT_DIR || join(homedir(), ".pi", "agent")

/** The usage library's entry: pi-usage's standalone.ts in `dir` if given, else in pi's install. */
export function findUsageLibrary(dir?: string): string | undefined {
  const root = dir || join(agentDir(), "git", "github.com", "goulinkh", "pi-usage")
  const entry = join(root, "src", "usage", "standalone.ts")
  return existsSync(entry) ? entry : undefined
}

export async function loadUsageLibrary(entry: string): Promise<UsageLibrary> {
  return import(pathToFileURL(entry).href) as Promise<UsageLibrary>
}

// OpenCode's login for a provider, if it has an active one.
const login = (credentials: Credential[], provider: string) =>
  credentials.find((credential) => credential.integrationID === provider && credential.active !== false)

/** Status runs for the model, or undefined to hide the status.
 *
 * Subscription quotas use pi's logins, read-only; usage belongs to the account, so it
 * matches OpenCode's while both log in to the same one. OpenCode's "openai" provider is
 * pi's "openai-codex" when OpenCode logged in with ChatGPT rather than an API key. The
 * OpenRouter key is the one OpenCode sends, else pi's literal key or OPENROUTER_API_KEY.
 */
export async function usageStatus(
  library: UsageLibrary,
  model: { providerID: string; modelID: string },
  credentials: Credential[],
  mode?: "left" | "used",
): Promise<StatusPart[] | undefined> {
  const chatgpt = model.providerID === "openai" && login(credentials, "openai")?.value?.type === "oauth"
  const provider = chatgpt ? "openai-codex" : model.providerID
  const resolveApiKey = async (id: string) => {
    const key = login(credentials, id)?.value
    if (key?.type === "key" && typeof key.key === "string" && key.key.trim() && !key.key.startsWith("!")) return key.key.trim()
    return library.loadApiKey(id)
  }
  const preferences = await library.loadUsagePreferences()
  try {
    const usage = await library.getUsage({ provider, id: model.modelID }, preferences.modelProviders, resolveApiKey)
    return usage ? library.formatStatusParts(usage, mode ?? preferences.usageMode) : undefined
  } catch (error) {
    // No login for a supported provider hides the status, as in pi.
    if (error instanceof library.MissingAuthError) return undefined
    return library.unavailableStatusParts()
  }
}
