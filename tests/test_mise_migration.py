"""Offline checks for migrating mise tools off the removed ubi backend."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class MiseMigrationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.calls = self.root / "calls"
        self.packages = self.root / "packages"
        self.packages.mkdir()
        shutil.copy2(ROOT / "packages/update.sh", self.packages)
        shutil.copy2(ROOT / "packages/common.sh", self.packages)
        for name in ("rex.sh", "herdr.sh", "opencode.sh", "claude-code.sh", "terminal-browser.sh", "sf-pro.sh", "maple-mono.sh"):
            (self.packages / name).write_text("#!/bin/sh\nexit 0\n")
        self.env = {
            **os.environ,
            "HOME": str(self.root),
            "BUN_INSTALL": str(self.root / ".bun"),
            "PATH": f"{self.bin}{os.pathsep}{os.defpath}",
            "CALLS": str(self.calls),
            "UBI_TOOLS": "",
            "FAIL_USE": "",
        }
        self.stub("uname", "echo TestOS\n")
        self.stub(
            "mise",
            'printf "mise %s\\n" "$*" >> "$CALLS"\n'
            'if [ "$1 $2 $3" = "config get -g" ]; then\n'
            '  case " $UBI_TOOLS " in\n'
            '    *" $4 "*) exit 0 ;;\n'
            '    *) exit 1 ;;\n'
            '  esac\n'
            'fi\n'
            'if [ "$1 $2" = "use -g" ] && [ "$3" = "$FAIL_USE" ]; then\n'
            '  exit 1\n'
            'fi\n',
        )

    def stub(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + body)
        path.chmod(0o755)

    def run_script(self, relpath, expected_status=0):
        result = subprocess.run(
            ["bash", str(self.root / relpath)],
            env=self.env,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, expected_status, result.stderr)
        return self.calls.read_text().splitlines()

    def test_update_migrates_legacy_ubi_entries_before_upgrade(self):
        self.env["UBI_TOOLS"] = 'tools."ubi:ajeetdsouza/zoxide" tools."ubi:lsd-rs/lsd"'
        calls = self.run_script("packages/update.sh")
        zoxide_use = calls.index("mise use -g github:ajeetdsouza/zoxide@latest")
        zoxide_unuse = calls.index("mise unuse -g --no-prune ubi:ajeetdsouza/zoxide")
        lsd_use = calls.index("mise use -g github:lsd-rs/lsd@latest")
        lsd_unuse = calls.index("mise unuse -g --no-prune ubi:lsd-rs/lsd")
        upgrade = calls.index("mise upgrade --yes")
        self.assertLess(zoxide_use, zoxide_unuse)
        self.assertLess(lsd_use, lsd_unuse)
        self.assertLess(zoxide_unuse, upgrade)
        self.assertLess(lsd_unuse, upgrade)

    def test_update_skips_migration_when_no_ubi_entries_exist(self):
        calls = self.run_script("packages/update.sh")
        self.assertFalse(any(call.startswith("mise use ") for call in calls))
        self.assertFalse(any(call.startswith("mise unuse ") for call in calls))
        self.assertIn("mise upgrade --yes", calls)

    def test_update_keeps_ubi_entry_when_github_install_fails(self):
        self.env["UBI_TOOLS"] = 'tools."ubi:ajeetdsouza/zoxide" tools."ubi:lsd-rs/lsd"'
        self.env["FAIL_USE"] = "github:ajeetdsouza/zoxide@latest"
        calls = self.run_script("packages/update.sh", expected_status=1)
        self.assertNotIn("mise unuse -g --no-prune ubi:ajeetdsouza/zoxide", calls)
        self.assertIn("mise use -g github:lsd-rs/lsd@latest", calls)
        self.assertIn("mise unuse -g --no-prune ubi:lsd-rs/lsd", calls)

    def test_common_removes_legacy_ubi_entries_after_github_use(self):
        self.env["UBI_TOOLS"] = 'tools."ubi:ajeetdsouza/zoxide" tools."ubi:lsd-rs/lsd"'
        for name in ("copilot", "pi", "bun", "omp"):
            self.stub(name, "exit 0\n")
        self.stub("juju", "echo 3.6.8-ubuntu-amd64\n")
        calls = self.run_script("packages/common.sh")
        self.assertLess(
            calls.index("mise use -g github:ajeetdsouza/zoxide@latest"),
            calls.index("mise unuse -g --no-prune ubi:ajeetdsouza/zoxide"),
        )
        self.assertLess(
            calls.index("mise use -g github:lsd-rs/lsd@latest"),
            calls.index("mise unuse -g --no-prune ubi:lsd-rs/lsd"),
        )


if __name__ == "__main__":
    unittest.main()
