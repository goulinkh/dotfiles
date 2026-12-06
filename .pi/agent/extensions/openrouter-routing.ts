import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

// pi sends compat.openRouterRouting (set in models.json from agent-models.txt) only
// with OpenAI-style requests. OpenRouter's Claude models use the Anthropic API, so
// apply the same routing to those requests here.
export default function (pi: ExtensionAPI) {
  pi.on("before_provider_request", (event, ctx) => {
    const model = ctx.model;
    const payload = event.payload;
    if (model?.provider !== "openrouter" || model.api !== "anthropic-messages" || !isRecord(payload)) {
      return;
    }
    const compat: unknown = model.compat;
    const routing = isRecord(compat) ? compat.openRouterRouting : undefined;
    if (!isRecord(routing)) return;

    const existing = isRecord(payload.provider) ? payload.provider : {};
    return { ...payload, provider: { ...existing, ...routing } };
  });
}
