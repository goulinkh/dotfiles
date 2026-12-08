#!/usr/bin/env bash
# Claude Code, pi, omp and OpenCode on every machine go through one magpie
# gateway on thinklab (.claude/settings.json; setup-agent-models.sh for the
# others), each with this machine's key (magpie/gateway-key prints it). There,
# Claude models run on thinklab's Claude login, and OpenRouter models on pi's
# OpenRouter key, pinned to their agent-models.txt upstreams by
# magpie/openrouter-pin.middleware.js.
#
# Usage:
#   setup-magpie.sh            on thinklab: build magpie if missing, configure it, and run
#                              it as a systemd user service on the Tailscale address;
#                              elsewhere: check this machine has a gateway key
#   setup-magpie.sh --update   on thinklab: also rebuild magpie from the newest source, as a
#                              weekly systemd timer does (Sundays, about 04:00), so the
#                              gateway keeps up with what the API providers expect
#   setup-magpie.sh key NAME   on thinklab: issue (or reissue) machine NAME's key and print it
#   setup-magpie.sh store-key  save the key read from stdin where apiKeyHelper reads it
#
# A new machine gets its key with:
#   ssh thinklab dotfiles/setup-magpie.sh key "$(hostname -s)" | ./setup-magpie.sh store-key
#
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATEWAY_HOST=thinklab
PORT=3425
WEB_PORT=3430
MAGPIE="$HOME/.local/bin/magpie"
SRC="$HOME/src/magpie"
MIDDLEWARE_SRC="$DIR/magpie/openrouter-pin.middleware.js"
MIDDLEWARE="$HOME/.config/magpie/middleware/openrouter-pin.middleware.js"
KEY_NAME=magpie-gateway-key
CREDSTORE="$HOME/.config/credstore.encrypted/$KEY_NAME"
CREDSTORE_PLAIN="$HOME/.config/credstore/$KEY_NAME"
export MAGPIE_NO_STATS=1 DO_NOT_TRACK=1

usage() {
  sed -n '9,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

on_gateway() { [ "$(hostname -s)" = "$GATEWAY_HOST" ]; }

# The OpenRouter models in agent-models.txt, as magpie names them (openrouter/<id>).
openrouter_models() {
  awk '!/^[[:space:]]*(#|$)/ && $2 ~ /^openrouter\// { print $2 }' "$DIR/agent-models.txt"
}

# The middleware's options: {"<OpenRouter model id>": "<upstream>"}.
openrouter_pins() {
  awk '!/^[[:space:]]*(#|$)/ && $2 ~ /^openrouter\// && $4 != "-" { sub(/^openrouter\//, "", $2); print $2, $4 }' \
    "$DIR/agent-models.txt" | jq -cRn '[inputs | split(" ") | {key: .[0], value: .[1]}] | from_entries'
}

# Routing groups Claude Code uses as group/<id>: Sol and Astra in /model
# (.claude/settings.json), Luna for the explorer agent (.claude/agents/explorer.md).
# Each is the id, then its models in the order magpie tries them. A model's turn
# stays on the model that began it.
ROUTING_GROUPS=(
  "gpt-6.2-sol codex/gpt-6.2-sol openrouter/openai/gpt-6.2-sol"
  "gpt-6.2-astra codex/gpt-6.2-astra openrouter/openai/gpt-6.2-astra"
  "gpt-6-luna codex/gpt-6-luna claude/claude-haiku-5-5"
)

# What every machine's key may use: Claude, the lineup's OpenRouter models, and the groups.
key_models() {
  local g
  echo 'claude/*'
  openrouter_models
  for g in "${ROUTING_GROUPS[@]}"; do echo "group/${g%% *}"; done
}

# pi's OpenRouter key: a literal, an environment variable name, or "!command".
openrouter_key() {
  local spec
  spec="$(jq -r '.openrouter.key // empty' "$HOME/.pi/agent/auth.json" 2>/dev/null)"
  case "$spec" in
    "") echo "   no OpenRouter key in ~/.pi/agent/auth.json — log in with pi, then re-run" >&2; return 1 ;;
    !*) sh -c "${spec#!}" ;;
    *)
      if [[ "$spec" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && [ -n "${!spec:-}" ]; then
        printf '%s' "${!spec}"
      else
        printf '%s' "$spec"
      fi
      ;;
  esac
}

has_systemd_user_creds() {
  command -v systemd-creds >/dev/null 2>&1 || return 1
  case "$(systemd-creds --help 2>&1)" in
    *--user*) return 0 ;;
    *) return 1 ;;
  esac
}

has_key() {
  case "$(uname -s)" in
    Darwin) security find-generic-password -s "$KEY_NAME" >/dev/null 2>&1 ;;
    *) [ -f "$CREDSTORE" ] || [ -f "$CREDSTORE_PLAIN" ] ;;
  esac
}

# OpenCode reads the gateway key from its own credentials (its background
# service sees no shell variables). REPLACE=1 swaps in a reissued key. The
# credential's id is fixed, so an import doesn't add a second one.
OPENCODE_CRED=cred_magpiegateway0000000000000
opencode_key() {
  local oc="$HOME/.opencode/bin/opencode"
  [ -x "$oc" ] && has_key || return 0
  if "$oc" auth list </dev/null 2>/dev/null | grep '^magpie ' >/dev/null; then
    [ "${REPLACE:-0}" = 1 ] || return 0
    "$oc" auth logout magpie "$OPENCODE_CRED" </dev/null >/dev/null 2>&1
  fi
  "$DIR/magpie/gateway-key" | jq -Rc --arg id "$OPENCODE_CRED" \
    '[{id: $id, integrationID: "magpie", label: "magpie gateway", active: true, value: {type: "key", key: .}}]' \
    | "$oc" auth import >/dev/null
  echo "   gave OpenCode the gateway key"
}

store_key() {
  local key
  key="$(tr -d '[:space:]')"
  [ -n "$key" ] || { echo "   no key on stdin" >&2; exit 1; }
  case "$(uname -s)" in
    Darwin) security add-generic-password -U -a "$USER" -s "$KEY_NAME" -w "$key" ;;
    *)
      if has_systemd_user_creds; then
        mkdir -p "$(dirname "$CREDSTORE")"
        printf '%s' "$key" | systemd-creds --user encrypt --name="$KEY_NAME" - "$CREDSTORE"
        rm -f "$CREDSTORE_PLAIN"
      else
        install -d -m 700 "$(dirname "$CREDSTORE_PLAIN")"
        (umask 077 && printf '%s' "$key" > "$CREDSTORE_PLAIN")
        chmod 600 "$CREDSTORE_PLAIN"
        rm -f "$CREDSTORE"
        echo "   systemd-creds --user unavailable; stored mode 0600 at $CREDSTORE_PLAIN"
      fi
      ;;
  esac
  echo "   saved the magpie gateway key"
  REPLACE=1 opencode_key
}

# A random key for machine NAME, allowed key_models. Reissuing one replaces the old key.
issue_key() {
  local name="$1" id key
  "$MAGPIE" gateway-key list 2>/dev/null | awk -v n="$name" 'NR > 1 && $2 == n { f = 1 } END { exit !f }' \
    || "$MAGPIE" gateway-key add "$name" >/dev/null
  id="$("$MAGPIE" gateway-key list | awk -v n="$name" 'NR > 1 && $2 == n && !done { print $1; done = 1 }')"
  key="$(openssl rand -hex 32)"
  printf '%s' "$key" | "$MAGPIE" gateway-key rotate "$id" --key - >/dev/null
  # shellcheck disable=SC2046
  "$MAGPIE" gateway-key models "$id" $(key_models) >/dev/null
  printf '%s\n' "$key"
}

# magpie's go.mod has replace directives, so go install can't build it; its
# Makefile's terminal-only build can. Builds only when the source changed or
# magpie is missing, and sets restart then.
build() {
  local before=""
  if ! command -v go >/dev/null 2>&1; then
    echo "   go is missing — install it (mise use -g go), then re-run: ./setup-magpie.sh" >&2
    return 1
  fi
  if [ -d "$SRC/.git" ]; then
    before="$(git -C "$SRC" rev-parse HEAD)"
    git -C "$SRC" pull -q --ff-only
  else
    mkdir -p "$(dirname "$SRC")"
    git clone -q --depth 1 https://github.com/yetone/magpie.git "$SRC"
  fi
  if [ -x "$MAGPIE" ] && [ "$before" = "$(git -C "$SRC" rev-parse HEAD)" ]; then
    echo "   magpie is up to date ($("$MAGPIE" --version))"
    return 0
  fi
  make -C "$SRC" cli >/dev/null
  mkdir -p "$(dirname "$MAGPIE")"
  install -m 755 "$SRC/magpie" "$MAGPIE"
  echo "   built $("$MAGPIE" --version)"
  restart=1
}

case "${1:-}" in
  key)
    on_gateway || { echo "run this on $GATEWAY_HOST" >&2; exit 1; }
    [ -n "${2:-}" ] || usage
    issue_key "$2"
    exit 0
    ;;
  store-key) store_key; exit 0 ;;
  "" | --update) ;;
  *) usage ;;
esac

echo "==> magpie"
opencode_key || echo "   couldn't give OpenCode the gateway key — re-run: ./setup-magpie.sh" >&2

if ! on_gateway; then
  if has_key; then
    echo "   Claude Code goes through magpie on $GATEWAY_HOST"
  else
    echo "   no gateway key, so Claude Code can't reach magpie on $GATEWAY_HOST — get one with:" >&2
    echo "   ssh $GATEWAY_HOST dotfiles/setup-magpie.sh key $(hostname -s) | ~/dotfiles/setup-magpie.sh store-key" >&2
  fi
  exit 0
fi

restart=0
if [ ! -x "$MAGPIE" ] || [ "${1:-}" = --update ]; then
  build
fi

# No daily usage ping.
"$MAGPIE" settings set noStats on >/dev/null
"$MAGPIE" settings set noUsageStats on >/dev/null

# OpenRouter on its Anthropic-compatible API, so Claude Code's requests pass
# through untranslated.
if ! "$MAGPIE" providers 2>/dev/null | grep -w openrouter >/dev/null; then
  openrouter_key | "$MAGPIE" provider add openrouter - >/dev/null
  echo "   added OpenRouter with pi's key"
fi
"$MAGPIE" provider set openrouter anthropic=https://openrouter.ai/api >/dev/null
for model in $(openrouter_models); do
  "$MAGPIE" provider models openrouter "+${model#openrouter/}" >/dev/null
  "$MAGPIE" model api "$model" anthropic >/dev/null
done

# The routing groups, (re)made only when missing or changed. Their OpenRouter
# models must be offered on OpenRouter first.
for g in "${ROUTING_GROUPS[@]}"; do
  read -r gid members <<<"$g"
  for model in $members; do
    case "$model" in
      openrouter/*) "$MAGPIE" provider models openrouter "+${model#openrouter/}" >/dev/null ;;
    esac
  done
  # magpie groups lists one as: <name> group/<id> order · stays turn <m1> → <m2>
  have="$("$MAGPIE" groups 2>/dev/null | awk -v g="group/$gid" '$2 == g && !done { $1 = $2 = ""; sub(/^ +/, ""); print; done = 1 }')"
  if [ "$have" != "order · stays turn ${members// / → }" ]; then
    "$MAGPIE" group add "$gid" "models=${members// /,}" routing=order stays=turn >/dev/null
    echo "   group/$gid: ${members// / → }"
  fi
done

# Every machine's key may use key_models, so a model added to agent-models.txt
# or a group added above reaches every machine on the next sync.
"$MAGPIE" gateway-key list 2>/dev/null | awk 'NR > 1 { print $1 }' | while read -r id; do
  # shellcheck disable=SC2046
  "$MAGPIE" gateway-key models "$id" $(key_models) >/dev/null
done

# The upstream pins.
mkdir -p "$(dirname "$MIDDLEWARE")"
if ! cmp -s "$MIDDLEWARE_SRC" "$MIDDLEWARE"; then
  cp "$MIDDLEWARE_SRC" "$MIDDLEWARE"
  restart=1
fi
"$MAGPIE" plugin list 2>/dev/null | grep -F "$MIDDLEWARE" >/dev/null || "$MAGPIE" plugin add "$MIDDLEWARE" >/dev/null
"$MAGPIE" plugin options "$MIDDLEWARE" "$(openrouter_pins)" >/dev/null

# The gateway on the Tailscale address only (other machines reach it, and
# without a key they get 401), plus the web UI on loopback (for tailscale
# serve). Re-installing in place (instead of uninstalling first) preserves the
# existing MAGPIE_WEB_KEY across updates. Note that `magpie daemon web on`
# drops MAGPIE_ADDR from the unit, so re-running this script restores both.
ip="$(tailscale ip -4 2>/dev/null | head -1)"
if [ -z "$ip" ]; then
  echo "   no Tailscale address — bring Tailscale up, then re-run: ./setup-magpie.sh" >&2
  exit 1
fi
addr="$ip:$PORT"
web_addr="127.0.0.1:$WEB_PORT"
unit="$HOME/.config/systemd/user/magpie.service"
if ! grep -qF "MAGPIE_ADDR=$addr" "$unit" 2>/dev/null \
  || ! grep -qF -- "--web=$web_addr" "$unit" 2>/dev/null; then
  MAGPIE_ADDR="$addr" "$MAGPIE" daemon install --web --addr "$web_addr" >/dev/null
  echo "   gateway service on $addr (web on $web_addr)"
elif [ "$restart" = 1 ]; then
  # Only on a change: a restart cuts off replies being streamed.
  "$MAGPIE" daemon restart >/dev/null
  echo "   restarted the gateway service"
fi
systemctl --user is-active -q magpie || "$MAGPIE" daemon start >/dev/null

# The web UI on the tailnet, over HTTPS: https://<this machine>:8443. It asks
# for magpie's web key; `magpie daemon web` prints the link with it (don't run
# `magpie daemon web on`, which rewrites the unit without MAGPIE_ADDR).
if ! tailscale serve status 2>/dev/null | grep -F "http://$web_addr" >/dev/null; then
  tailscale serve --bg --https=8443 "http://$web_addr" >/dev/null
  echo "   web UI on https://$(tailscale status --self --json | jq -r '.Self.DNSName | rtrimstr(".")'):8443"
fi

# The weekly update. A fixed PATH, so reruns from other shells leave the unit as
# it is; mise's shims give it go.
units="$HOME/.config/systemd/user"
service="$(cat <<EOF
[Unit]
Description=Update the magpie gateway from its newest source

[Service]
Type=oneshot
Environment=PATH=$HOME/.local/bin:$HOME/.local/share/mise/shims:/usr/local/bin:/usr/bin:/bin
ExecStart=/bin/bash $DIR/setup-magpie.sh --update
EOF
)"
timer="$(cat <<EOF
[Unit]
Description=Update the magpie gateway weekly

[Timer]
OnCalendar=Sun *-*-* 04:00
RandomizedDelaySec=30m
Persistent=true

[Install]
WantedBy=timers.target
EOF
)"
if [ "$(cat "$units/magpie-update.service" 2>/dev/null)" != "$service" ] \
  || [ "$(cat "$units/magpie-update.timer" 2>/dev/null)" != "$timer" ] \
  || ! systemctl --user is-enabled -q magpie-update.timer 2>/dev/null; then
  mkdir -p "$units"
  printf '%s\n' "$service" >"$units/magpie-update.service"
  printf '%s\n' "$timer" >"$units/magpie-update.timer"
  systemctl --user daemon-reload
  systemctl --user enable --now magpie-update.timer >/dev/null 2>&1
  echo "   magpie-update.timer rebuilds magpie weekly (journalctl --user -u magpie-update)"
fi

if [ "$(loginctl show-user "$USER" -p Linger --value 2>/dev/null)" != yes ]; then
  echo "   the gateway stops at logout — keep it running with: sudo loginctl enable-linger $USER" >&2
fi
echo "   gateway on $addr, pins $(openrouter_pins)"
