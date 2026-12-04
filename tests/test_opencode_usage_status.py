"""Offline checks for the OpenCode usage-status plugin's choices around pi-usage.

A stub pi-usage records what the plugin asks for, so these check which provider and
key the plugin picks and when it hides the status, without network or logins.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / ".config/opencode/plugins/usage-status/lib/usage.ts"

STUB = """
export class MissingAuthError extends Error {}
export async function loadApiKey(provider) { return process.env.STUB_PI_KEY }
export async function loadUsagePreferences() { return { usageMode: "used", modelProviders: { "proxy/m": "anthropic" } } }
export async function getUsage(model, modelProviders, resolveApiKey) {
  if (model.provider === "missing") throw new MissingAuthError("missing")
  if (model.provider === "broken") throw new Error("503")
  if (!["openai-codex", "openrouter", "anthropic"].includes(model.provider)) return null
  return { model, key: model.provider === "openrouter" ? await resolveApiKey("openrouter") : undefined, mapped: modelProviders }
}
export function formatStatusParts(usage, mode) { return [{ text: JSON.stringify({ ...usage, mode }) }] }
export function unavailableStatusParts() { return [{ text: "unavailable", color: "warning" }] }
"""

RUN = """
import { findPiUsage, loadPiUsage, usageStatus } from %s
const [dir, providerID, credentials, mode] = process.argv.slice(2)
const entry = findPiUsage(dir)
const parts = await usageStatus(await loadPiUsage(entry), { providerID, modelID: "m" }, JSON.parse(credentials), mode || undefined)
console.log(JSON.stringify(parts === undefined ? null : parts[0].text.startsWith("{") ? JSON.parse(parts[0].text) : parts[0].text))
"""

OPENROUTER = {"integrationID": "openrouter", "active": True, "value": {"type": "key", "key": " sk-or-opencode "}}
CHATGPT = {"integrationID": "openai", "active": True, "value": {"type": "oauth", "access": "a", "refresh": "r"}}


@unittest.skipUnless(shutil.which("bun"), "needs Bun")
class UsageStatusTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.pi_usage = self.tmp / "pi-usage"
        (self.pi_usage / "src/usage").mkdir(parents=True)
        (self.pi_usage / "src/usage/standalone.ts").write_text(STUB)
        self.script = self.tmp / "run.ts"
        self.script.write_text(RUN % json.dumps(str(LIB)))
        self.env = {**os.environ, "STUB_PI_KEY": "sk-or-pi", "PI_CODING_AGENT_DIR": str(self.tmp / "agent")}

    def status(self, provider, credentials=(), mode="", pi_usage=None, env=None):
        out = subprocess.run(
            ["bun", str(self.script), str(self.pi_usage if pi_usage is None else pi_usage), provider, json.dumps(list(credentials)), mode],
            env={**self.env, **(env or {})}, capture_output=True, text=True, check=True,
        )
        return json.loads(out.stdout)

    def test_openrouter_uses_the_key_opencode_sends(self):
        self.assertEqual(self.status("openrouter", [OPENROUTER])["key"], "sk-or-opencode")

    def test_openrouter_falls_back_to_pi_without_a_usable_opencode_key(self):
        for credential in (
            None,
            {**OPENROUTER, "active": False},
            {**OPENROUTER, "value": {"type": "key", "key": "!security find-generic-password -ws openrouter"}},
            {**OPENROUTER, "value": {"type": "oauth"}},
        ):
            with self.subTest(credential=credential):
                self.assertEqual(self.status("openrouter", [credential] if credential else [])["key"], "sk-or-pi")

    def test_openai_is_codex_only_with_a_chatgpt_login(self):
        self.assertEqual(self.status("openai", [CHATGPT])["model"]["provider"], "openai-codex")
        api_key = {"integrationID": "openai", "active": True, "value": {"type": "key", "key": "sk-x"}}
        self.assertIsNone(self.status("openai", [api_key]))
        self.assertIsNone(self.status("openai"))

    def test_uses_pi_settings_unless_the_plugin_sets_a_mode(self):
        usage = self.status("anthropic")
        self.assertEqual((usage["mode"], usage["mapped"]), ("used", {"proxy/m": "anthropic"}))
        self.assertEqual(self.status("anthropic", mode="left")["mode"], "left")

    def test_hides_unsupported_providers_and_missing_logins_but_reports_failures(self):
        self.assertIsNone(self.status("zai-coding-plan"))
        self.assertIsNone(self.status("missing"))
        self.assertEqual(self.status("broken"), "unavailable")

    def test_finds_pi_usage_in_pis_install(self):
        install = self.tmp / "agent/git/github.com/goulinkh/pi-usage"
        shutil.copytree(self.pi_usage, install)
        self.assertEqual(self.status("anthropic", pi_usage="")["model"]["provider"], "anthropic")


if __name__ == "__main__":
    unittest.main()
