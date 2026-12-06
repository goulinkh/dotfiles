// magpie gateway middleware: pin OpenRouter models to one upstream with zero
// data retention, as pi, omp and OpenCode do. setup-magpie.sh sets its options
// from agent-models.txt, mapping an OpenRouter model id to its upstream:
//   {"google/gemini-4-neon": "google-vertex/global/priority"}
// onProvider runs per try, so only requests sent to OpenRouter are changed.
export function onProvider(body, ctx) {
  const p = ctx.provider
  const pin = p && p.id === "openrouter" && ctx.options ? ctx.options[p.model] : undefined
  if (typeof pin !== "string" || !pin) return
  body.provider = { only: [pin], zdr: true }
  return body
}
