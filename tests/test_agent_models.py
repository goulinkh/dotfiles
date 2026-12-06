"""Offline checks for setup-agent-models.sh and agent-models.txt.

Run with: python3 -m unittest discover -s tests
"""

import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
FILES = [
    "agent-models.txt",
    "setup-agent-models.sh",
    ".pi/agent/settings.json",
    ".pi/agent/models.json",
    ".omp/agent/config.yml",
    ".omp/agent/models.yaml",
    ".config/opencode/opencode.jsonc",
]


@unittest.skipUnless(shutil.which("jq"), "needs jq")
class AgentModelTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for name in FILES:
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / name, self.root / name)

    def run_script(self, *args, root=None):
        return subprocess.run(
            ["bash", str((root or self.root) / "setup-agent-models.sh"), *args],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_repository_configs_match_the_lineup(self):
        result = self.run_script("--check", root=ROOT)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_a_new_lineup_reaches_every_config_and_reruns_change_nothing(self):
        (self.root / "agent-models.txt").write_text(
            "default  openrouter/anthropic/claude-opus-5.5  medium  anthropic\n"
            "fable    anthropic/claude-fable-5-2            xhigh   -\n"
        )
        self.assertEqual(self.run_script("--check").returncode, 1)
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.run_script("--check").returncode, 0)

        settings = json.loads((self.root / ".pi/agent/settings.json").read_text())
        self.assertEqual(settings["defaultProvider"], "openrouter")
        self.assertEqual(settings["defaultModel"], "anthropic/claude-opus-5.5")
        self.assertEqual(
            settings["enabledModels"],
            ["openrouter/anthropic/claude-opus-5.5", "anthropic/claude-fable-5-2"],
        )
        self.assertEqual(settings["modelThinkingLevels"]["openrouter/anthropic/claude-opus-5.5"], "medium")
        self.assertIn("packages", settings)

        models = json.loads((self.root / ".pi/agent/models.json").read_text())
        overrides = models["providers"]["openrouter"]["modelOverrides"]
        self.assertEqual(list(overrides), ["anthropic/claude-opus-5.5"])
        self.assertEqual(overrides["anthropic/claude-opus-5.5"]["compat"]["openRouterRouting"]["only"], ["anthropic"])
        self.assertNotIn("compat", models["providers"]["anthropic"]["modelOverrides"]["claude-fable-5-2"])
        self.assertIn("models", models["providers"]["anthropic"])

        config = (self.root / ".omp/agent/config.yml").read_text()
        self.assertIn("modelRoles:\n  default: openrouter/anthropic/claude-opus-5.5:medium\n", config)
        self.assertIn("cycleOrder:\n  - default\n  - fable\n", config)
        self.assertIn("  smol: ", config)
        self.assertNotIn("gemini-4-neon", config)
        self.assertNotIn("  opus: ", config)
        self.assertIn("only: [anthropic]", (self.root / ".omp/agent/models.yaml").read_text())

        opencode = (self.root / ".config/opencode/opencode.jsonc").read_text()
        self.assertIn('"model": "openrouter/anthropic/claude-opus-5.5#medium",', opencode)
        self.assertNotIn("gemini-4-neon", opencode)
        self.assertIn('"plugins": [', opencode)

        before = {name: (self.root / name).read_bytes() for name in FILES}
        self.assertEqual(self.run_script().returncode, 0)
        self.assertEqual(before, {name: (self.root / name).read_bytes() for name in FILES})

    def test_the_first_model_must_be_omps_default_role(self):
        (self.root / "agent-models.txt").write_text("main openrouter/google/gemini-4-neon xhigh -\n")
        result = self.run_script()
        self.assertEqual(result.returncode, 1)
        self.assertIn('must be "default"', result.stderr)


if __name__ == "__main__":
    unittest.main()
