#!/usr/bin/env bash
# Write the model lineup in agent-models.txt into the pi, omp and OpenCode
# configs in this repository, which files.sh links into $HOME. Each agent gets a
# "magpie" provider for the gateway on thinklab (setup-magpie.sh) holding the
# lineup, and starts on it, so every machine has every model with only its
# gateway key. The direct providers keep their overrides, for use by hand.
#   pi        .pi/agent/settings.json  default, enabled models, thinking levels
#             .pi/agent/models.json    modelOverrides: context caps, OpenRouter upstream
#   omp       .omp/agent/config.yml    enabledModels, modelRoles, cycleOrder
#             .omp/agent/models.yaml   modelOverrides: context caps, OpenRouter upstream
#   OpenCode  .config/opencode/opencode.jsonc  the generated region: model and providers
#
# Other settings in those files are left alone, apart from formatting: JSON is
# rewritten by jq. pi's "models" entries and omp model roles that aren't in the
# lineup are kept.
#
# Usage: setup-agent-models.sh [--check]
#   --check  exit 1 if the configs don't match agent-models.txt; change nothing
#
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINEUP="$DIR/agent-models.txt"
CONTEXT_WINDOW=256000
MAX_OUTPUT=128000

if ! command -v jq >/dev/null 2>&1; then
  echo "   jq is missing — install it, then re-run: ./setup-agent-models.sh" >&2
  exit 1
fi

# The lineup as a JSON array of {role, provider, id, model, thinking, upstream}.
lineup="$(awk '!/^[[:space:]]*(#|$)/ { print $1, $2, $3, $4 }' "$LINEUP" | jq -Rn '
  [inputs | split(" ") | {
    role: .[0],
    model: .[1],
    provider: (.[1] | split("/")[0]),
    id: (.[1] | split("/")[1:] | join("/")),
    thinking: .[2],
    upstream: (if .[3] == "-" or .[3] == null then null else .[3] end)
  }]
  | map(. + {
      gateway: (if .provider == "anthropic" then "claude/\(.id)" else .model end),
      claude: (.id | test("claude"))
    })')"
if [ "$(jq 'length' <<<"$lineup")" -eq 0 ]; then
  echo "   $LINEUP lists no models" >&2
  exit 1
fi
if bad="$(jq -er '.[] | select(.id == "" or .thinking == null) | .model' <<<"$lineup")"; then
  echo "   $LINEUP: incomplete line for $bad" >&2
  exit 1
fi
if [ "$(jq -r '.[0].role' <<<"$lineup")" != default ]; then
  echo "   $LINEUP: the first model's role must be \"default\", the role omp starts with" >&2
  exit 1
fi

# OpenRouter provider routing for one lineup entry, or null: only its upstream, and
# only with zero data retention. omp's openRouterRouting accepts "only" and "order"
# alone, so omp gets the upstream without the zdr filter.
ROUTING='def routing: if .upstream then {only: [.upstream], zdr: true} else null end;'

# The magpie gateway, and the command that prints this machine's key for it.
GATEWAY_URL=http://thinklab.tailc2d9.ts.net:3425
GATEWAY_KEY='!~/dotfiles/magpie/gateway-key'
GW="--arg url $GATEWAY_URL --arg key $GATEWAY_KEY"

# Replace a file's content only when it changed, writing through symlinks.
replace() {
  local file="$1" content="$2"
  if [ "$content" != "$(cat "$file")" ]; then
    printf '%s\n' "$content" >"$file"
  fi
}

# Replace a top-level YAML block (KEY: and its indented lines) with BLOCK,
# or append BLOCK when KEY is absent.
yaml_block() {
  local file="$1" key="$2" block="$3"
  KEY="$key" BLOCK="$block" awk '
    BEGIN { key = ENVIRON["KEY"]; block = ENVIRON["BLOCK"] }
    skipping && /^[ -]/ { next }
    { skipping = 0 }
    $0 ~ "^" key ":" { print block; skipping = 1; done = 1; next }
    { print }
    END { if (!done) print block }
  ' "$file"
}

apply() {
  local root="$1"
  local pi_settings="$root/.pi/agent/settings.json"
  local pi_models="$root/.pi/agent/models.json"
  local omp_config="$root/.omp/agent/config.yml"
  local omp_models="$root/.omp/agent/models.yaml"
  local opencode="$root/.config/opencode/opencode.jsonc"

  # pi: the default, the models offered in /model and Ctrl+P, and their thinking levels.
  replace "$pi_settings" "$(jq --argjson l "$lineup" '
    .defaultProvider = "magpie"
    | .defaultModel = $l[0].gateway
    | .enabledModels = [$l[] | "magpie/\(.gateway)"]
    | .modelThinkingLevels = ($l | map({key: "magpie/\(.gateway)", value: .thinking}) | from_entries)
  ' "$pi_settings")"

  # pi: the magpie provider, and context caps and OpenRouter upstreams for the
  # lineup's direct providers. Claude models refuse thinking off.
  # shellcheck disable=SC2086
  replace "$pi_models" "$(jq --argjson l "$lineup" --argjson ctx "$CONTEXT_WINDOW" --argjson out "$MAX_OUTPUT" $GW "$ROUTING"'
    .providers |= (
      (del(.magpie) | with_entries(.value |= del(.modelOverrides) | select(.value != {})))
      * ($l | group_by(.provider) | map({
          key: .[0].provider,
          value: {modelOverrides: (map({
            key: .id,
            value: ({contextWindow: $ctx, maxTokens: $out}
              + (routing as $r | if $r then {compat: {openRouterRouting: $r}} else {} end))
          }) | from_entries)}
        }) | from_entries)
    )
    | .providers.magpie = {
        name: "magpie",
        baseUrl: $url,
        api: "anthropic-messages",
        apiKey: $key,
        models: [$l[] | {
          id: .gateway,
          reasoning: true,
          input: ["text", "image"],
          contextWindow: $ctx,
          maxTokens: $out,
          thinkingLevelMap: (if .claude then {off: null, xhigh: "xhigh", max: "max"} else {xhigh: "xhigh"} end),
          compat: {forceAdaptiveThinking: true}
        }]
      }
  ' "$pi_models")"

  # omp: the same, generated whole.
  # shellcheck disable=SC2086
  replace "$omp_models" "$(jq -rn --argjson l "$lineup" --argjson ctx "$CONTEXT_WINDOW" --argjson out "$MAX_OUTPUT" $GW "$ROUTING"'
    "# Written by setup-agent-models.sh from agent-models.txt; edit that file instead.",
    "providers:",
    ($l | group_by(.provider)[] |
      "  \(.[0].provider):", "    modelOverrides:",
      (.[] |
        "      \(.id):",
        "        contextWindow: \($ctx)",
        "        maxTokens: \($out)",
        (routing // empty |
          "        compat:",
          "          openRouterRouting:",
          "            only: [\(.only | join(", "))]"))),
    "  magpie:",
    "    baseUrl: \($url)",
    "    api: anthropic-messages",
    "    apiKey: \($key | @json)",
    "    models:",
    ($l[] |
      "      - id: \(.gateway)",
      "        reasoning: true",
      "        thinking:",
      "          mode: anthropic-adaptive",
      "          efforts: [low, medium, high, xhigh\(if .claude then ", max" else "" end)]",
      "        input: [text, image]",
      "        contextWindow: \($ctx)",
      "        maxTokens: \($out)")
  ')"

  # omp: enabled models, a role per lineup entry, and the cycle through those roles.
  # Roles outside the cycle (smol and other utility roles) are kept; roles the
  # previous cycle held belonged to an earlier lineup and are dropped.
  local roles kept config
  roles="$(jq -r '.[].role' <<<"$lineup")"
  kept="$(ROLES="$roles" awk '
    BEGIN { n = split(ENVIRON["ROLES"], r, "\n"); for (i = 1; i <= n; i++) managed[r[i]] = 1 }
    /^[^ -]/ { block = $1 }
    block == "cycleOrder:" && /^  - / { managed[$2] = 1 }
    block == "modelRoles:" && /^  [^ ]/ { k = $1; sub(/:$/, "", k); roles[++m] = k; line[k] = $0 }
    END { for (i = 1; i <= m; i++) if (!(roles[i] in managed)) print line[roles[i]] }
  ' "$omp_config")"
  config="$(yaml_block "$omp_config" enabledModels "$(jq -r '"enabledModels:", (.[] | "  - magpie/\(.gateway)")' <<<"$lineup")")"
  config="$(yaml_block <(printf '%s\n' "$config") modelRoles "$(
    jq -r '"modelRoles:", (.[] | "  \(.role): magpie/\(.gateway):\(.thinking)")' <<<"$lineup"
    [ -n "$kept" ] && printf '%s\n' "$kept"
  )")"
  config="$(yaml_block <(printf '%s\n' "$config") cycleOrder "$(jq -r '"cycleOrder:", (.[] | "  - \(.role)")' <<<"$lineup")")"
  replace "$omp_config" "$config"

  # OpenCode: the region between the setup-agent-models.sh markers. The model
  # carries the default's thinking level as its variant. setup-magpie.sh stores
  # the gateway key in OpenCode's credentials.
  local region
  # shellcheck disable=SC2086
  region="$(jq -n --argjson l "$lineup" --argjson ctx "$CONTEXT_WINDOW" --argjson out "$MAX_OUTPUT" $GW "$ROUTING"'
    {
      model: "magpie/\($l[0].gateway)#\($l[0].thinking)",
      providers: ($l | group_by(.provider) | map({
        key: .[0].provider,
        value: {models: (map({
          key: .id,
          value: ({limit: {context: $ctx, output: $out}}
            + (routing as $r | if $r then {body: {provider: $r}} else {} end))
        }) | from_entries)}
      }) | from_entries) + {magpie: {
        name: "magpie",
        package: "@opencode/ai/providers/anthropic-compatible",
        settings: {baseURL: "\($url)/v1"},
        models: ($l | map({key: .gateway, value: {limit: {context: $ctx, output: $out}}}) | from_entries)
      }}
    }' | sed '1d;$d' | sed '$s/$/,/')"
  replace "$opencode" "$(REGION="$region" awk '
    /\/\/ setup-agent-models.sh: begin/ { print; print ENVIRON["REGION"]; skipping = 1; found = 1; next }
    /\/\/ setup-agent-models.sh: end/ { skipping = 0 }
    !skipping { print }
    END { if (!found) exit 1 }
  ' "$opencode")" || { echo "   no setup-agent-models.sh markers in $opencode" >&2; exit 1; }
}

FILES=(.pi/agent/settings.json .pi/agent/models.json .omp/agent/config.yml .omp/agent/models.yaml
  .config/opencode/opencode.jsonc)

if [ "${1:-}" = "--check" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  for f in "${FILES[@]}"; do
    mkdir -p "$tmp/$(dirname "$f")"
    cp "$DIR/$f" "$tmp/$f"
  done
  apply "$tmp"
  status=0
  for f in "${FILES[@]}"; do
    if ! cmp -s "$DIR/$f" "$tmp/$f"; then
      echo "$f doesn't match agent-models.txt — run ./setup-agent-models.sh" >&2
      status=1
    fi
  done
  exit "$status"
fi

echo "==> Agent models"
before="$(cat "${FILES[@]/#/$DIR/}" | cksum)"
apply "$DIR"
if [ "$before" = "$(cat "${FILES[@]/#/$DIR/}" | cksum)" ]; then
  echo "   pi, omp and OpenCode already match agent-models.txt"
else
  echo "   updated pi, omp and OpenCode from agent-models.txt (default: magpie/$(jq -r '.[0].gateway' <<<"$lineup"))"
  echo "   OpenCode picks up the change after: opencode service restart"
fi
