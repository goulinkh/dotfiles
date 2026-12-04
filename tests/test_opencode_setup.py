"""Offline checks for setup-opencode.sh: TUI settings, Rex theme, Pi credentials.

Run with: python3 -m unittest discover -s tests
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
COPILOT_API = "https://api.business.githubcopilot.com"


@unittest.skipUnless(
    shutil.which("jq") and (shutil.which("bun") or shutil.which("node")),
    "needs jq and Bun or Node",
)
class OpenCodeSetupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.bin = self.home / "stubs"
        self.bin.mkdir()
        self.config = self.home / ".config" / "opencode"
        self.existing = self.home / "existing.json"
        self.imported = self.home / "imported.json"
        self.existing.write_text("[]")
        self.env = {
            **os.environ,
            "HOME": str(self.home),
            "XDG_CONFIG_HOME": str(self.home / ".config"),
            "PATH": f"{self.bin}{os.pathsep}{os.environ['PATH']}",
            "EXISTING": str(self.existing),
            "IMPORTED": str(self.imported),
        }
        self.env.pop("PI_CODING_AGENT_DIR", None)
        opencode = self.home / ".opencode" / "bin" / "opencode"
        opencode.parent.mkdir(parents=True)
        opencode.write_text(
            "#!/bin/sh\n"
            'case "$1 $2" in\n'
            '  "auth export") cat "$EXISTING" ;;\n'
            '  "auth import") cat > "$IMPORTED" ;;\n'
            "  *) exit 1 ;;\n"
            "esac\n"
        )
        opencode.chmod(0o755)
        curl = self.bin / "curl"
        curl.write_text(f"#!/bin/sh\necho '{{\"endpoints\": {{\"api\": \"{COPILOT_API}\"}}}}'\n")
        curl.chmod(0o755)
        self.pi_auth = {
            "openrouter": {"type": "api_key", "key": "sk-or-test"},
            "github-copilot": {"type": "oauth", "refresh": "ghu_test", "access": "tid=x", "expires": 1},
            "anthropic": {"type": "oauth", "refresh": "sk-ant-r", "access": "sk-ant-a", "expires": 1},
        }
        pi = self.home / ".pi" / "agent" / "auth.json"
        pi.parent.mkdir(parents=True)
        pi.write_text(json.dumps(self.pi_auth))

    def run_setup(self):
        result = subprocess.run(
            ["bash", str(ROOT / "setup-opencode.sh")],
            env=self.env,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def imported_ids(self):
        if not self.imported.exists():
            return []
        return [cred["integrationID"] for cred in json.loads(self.imported.read_text())]

    def test_copies_openrouter_and_copilot_but_not_rotating_logins(self):
        self.run_setup()
        creds = {c["integrationID"]: c for c in json.loads(self.imported.read_text())}
        self.assertEqual(sorted(creds), ["github-copilot", "openrouter"])
        self.assertEqual(creds["openrouter"]["value"], {"type": "key", "key": "sk-or-test"})
        copilot = creds["github-copilot"]["value"]
        self.assertEqual((copilot["refresh"], copilot["access"]), ("ghu_test", "ghu_test"))
        self.assertEqual(copilot["metadata"], {"apiEndpoint": COPILOT_API})

    def test_keeps_an_integration_opencode_logged_in_by_itself(self):
        self.existing.write_text(json.dumps([
            {"id": "cred_own", "integrationID": "github-copilot", "value": {"type": "oauth"}},
        ]))
        self.run_setup()
        self.assertEqual(self.imported_ids(), ["openrouter"])

    def test_rerun_with_current_copies_imports_nothing(self):
        self.run_setup()
        self.existing.write_text(self.imported.read_text())
        self.imported.unlink()
        result = self.run_setup()
        self.assertFalse(self.imported.exists())
        self.assertIn("nothing new to copy", result.stdout)

    def test_merges_tui_settings_and_writes_the_rex_theme(self):
        self.config.mkdir(parents=True)
        (self.config / "cli.json").write_text(json.dumps({
            "theme": {"name": "opencode", "mode": "dark"},
            "mouse": False,
        }))
        self.run_setup()
        cli = json.loads((self.config / "cli.json").read_text())
        self.assertEqual(cli["theme"], {"name": "rex", "mode": "dark"})
        self.assertIs(cli["mouse"], False)
        theme = json.loads((self.config / "themes" / "rex.json").read_text())
        self.assertEqual(theme["rex"], {"dark": "merino-dark", "light": "merino-light"})
        self.assertEqual(theme["base"]["background"]["base"], "transparent")

    def test_skips_machines_without_opencode(self):
        shutil.rmtree(self.home / ".opencode")
        result = self.run_setup()
        self.assertIn("not installed", result.stdout)
        self.assertFalse((self.config / "cli.json").exists())


if __name__ == "__main__":
    unittest.main()
