"""Offline checks for terminal-browser's apt runtime setup."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "packages" / "terminal-browser.sh"


class TerminalBrowserTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.bin = self.home / ".local" / "bin"
        self.bin.mkdir(parents=True)
        self.calls = self.home / "calls"
        self.env = {
            **os.environ,
            "HOME": str(self.home),
            "XDG_STATE_HOME": str(self.home / "state"),
            "PATH": os.defpath,
            "CALLS": str(self.calls),
            "NATIVE_PACKAGES": "libgbm1 libnss3 libudev1",
            "T64_CANDIDATE": "1.0-1",
            "APT_INSTALL_STATUS": "0",
        }
        self.stub("uname", "echo Linux\n")
        self.stub("dpkg", "echo amd64\n")
        self.stub("dpkg-query", '''
            case " $NATIVE_PACKAGES " in
                *" ${3%:amd64} "*) printf installed ;;
                *) exit 1 ;;
            esac
        ''')
        self.stub("apt-cache", '''
            case "$2" in
                libgtk-3-0t64|libcups2t64|libasound2t64)
                    printf '  Candidate: %s\\n' "$T64_CANDIDATE" ;;
            esac
        ''')
        self.stub("apt-get", "exit 99\n")  # Never use the host's package manager.
        self.stub("sudo", '''
            printf 'sudo %s\\n' "$*" >> "$CALLS"
            if [ "$2" = install ]; then exit "$APT_INSTALL_STATUS"; fi
        ''')
        self.stub("terminal-browser", 'printf "browser %s\\n" "$*" >> "$CALLS"\n')
        self.stub("setsid", 'shift; exec "$@"\n')

    def stub(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + body)
        path.chmod(0o755)

    def run_script(self, expected_status=0):
        result = subprocess.run(
            ["bash", str(SCRIPT)], env=self.env, capture_output=True, text=True, timeout=10
        )
        self.assertEqual(result.returncode, expected_status, result.stderr)
        return self.calls.read_text().splitlines()

    def test_missing_libraries_are_installed_before_upgrading_existing_browser(self):
        for candidate, expected in [
            ("1.0-1", "libgtk-3-0t64 libcups2t64 libasound2t64 libxdamage1"),
            ("(none)", "libgtk-3-0 libcups2 libasound2 libxdamage1"),
        ]:
            with self.subTest(candidate=candidate):
                self.env["T64_CANDIDATE"] = candidate
                self.calls.write_text("")
                self.assertEqual(self.run_script(), [
                    "sudo apt-get update -qq",
                    f"sudo apt-get install -y --no-install-recommends {expected}",
                    "browser upgrade",
                    "browser setup",
                ])

    def test_installed_libraries_do_not_require_sudo(self):
        self.env["NATIVE_PACKAGES"] += " libgtk-3-0t64 libcups2t64 libasound2t64 libxdamage1"
        self.assertEqual(self.run_script(), ["browser upgrade", "browser setup"])

    def test_apt_failure_stops_before_running_the_browser(self):
        self.env["APT_INSTALL_STATUS"] = "42"
        self.assertFalse(any(call.startswith("browser ") for call in self.run_script(42)))
