"""Offline checks for the Claude memory vault sync (.claude/memory-vault/vault-sync.sh).

Run with: python3 -m unittest discover -s tests
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / ".claude" / "memory-vault" / "vault-sync.sh"


def sanitize(path):
    return "".join(c if c.isascii() and c.isalnum() else "-" for c in str(path))


@unittest.skipUnless(shutil.which("git"), "needs git")
class ClaudeMemoryVaultTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name).resolve()
        self.remote = self.base / "remote.git"
        self.git("init", "-q", "--bare", "-b", "main", str(self.remote))

    def git(self, *args, cwd=None):
        return subprocess.run(
            ["git", *args], cwd=cwd, check=True, capture_output=True, text=True, env=self.git_env()
        ).stdout

    def git_env(self, home=None):
        env = {
            **os.environ,
            "GIT_AUTHOR_NAME": "t",
            "GIT_AUTHOR_EMAIL": "t@example.com",
            "GIT_COMMITTER_NAME": "t",
            "GIT_COMMITTER_EMAIL": "t@example.com",
            "GIT_CONFIG_GLOBAL": os.devnull,
        }
        if home:
            env.update(HOME=str(home), CLAUDE_MEMORY_VAULT=str(home / "vault"))
            env.pop("CLAUDE_CONFIG_DIR", None)
        return env

    def machine(self, name):
        home = self.base / name
        home.mkdir()
        self.git("clone", "-q", str(self.remote), str(home / "vault"))
        self.git("symbolic-ref", "HEAD", "refs/heads/main", cwd=home / "vault")
        shutil.copy(ROOT / ".claude/memory-vault/vault-template/.gitattributes", home / "vault")
        return home

    def run_sync(self, home, mode, *args, stdin=None):
        env = {**self.git_env(home), "CLAUDE_MEMORY_VAULT_NO_SYNC": "1"}
        return subprocess.run(
            ["bash", str(SCRIPT), mode, *args], capture_output=True, text=True, env=env, check=True, input=stdin
        )

    def repo(self, path, remote):
        path.mkdir(parents=True)
        self.git("init", "-q", "-b", "main", cwd=path)
        self.git("remote", "add", "origin", remote, cwd=path)
        self.git("commit", "-q", "--allow-empty", "-m", "init", cwd=path)
        return path

    def link_of(self, home, path):
        return Path(os.readlink(home / ".claude/projects" / sanitize(path) / "memory"))

    def memory(self, home, path, files):
        folder = home / ".claude/projects" / sanitize(path) / "memory"
        folder.mkdir(parents=True)
        for name, text in files.items():
            (folder / name).write_text(text)
        return folder

    def test_links_projects_under_machine_independent_keys(self):
        home = self.machine("a")
        disk = self.base / "disk" / "Lab"
        (disk / "x").mkdir(parents=True)
        (home / "Lab").symlink_to(disk)
        self.memory(home, home, {"MEMORY.md": "- [a](a.md) — a\n", "a.md": "A\n"})
        self.memory(home, home / "Lab/x", {"MEMORY.md": "- [b](b.md) — b\n", "b.md": "B\n"})
        self.memory(home, disk / "x", {"MEMORY.md": "- [c](c.md) — c\n", "c.md": "C\n", "b.md": "B2\n"})
        self.memory(home, "/private/tmp", {"MEMORY.md": "- [t](t.md) — t\n", "t.md": "T\n"})

        self.run_sync(home, "link")

        projects = home / "vault/projects"
        self.assertEqual(sorted(p.name for p in projects.iterdir()), ["home", "home-Lab-x", "root-private-tmp"])
        for path, key in [(home, "home"), (home / "Lab/x", "home-Lab-x"), (disk / "x", "home-Lab-x")]:
            link = home / ".claude/projects" / sanitize(path) / "memory"
            self.assertTrue(link.is_symlink(), link)
            self.assertEqual(Path(os.readlink(link)), projects / key)
        merged = projects / "home-Lab-x"
        self.assertEqual((merged / "b.md").read_text(), "B\n")
        self.assertEqual((merged / "c.md").read_text(), "C\n")
        copy = next(merged.glob("b-from-*.md"))
        self.assertEqual(copy.read_text(), "B2\n")
        index = (merged / "MEMORY.md").read_text().splitlines()
        self.assertEqual(index[:2], ["- [b](b.md) — b", "- [c](c.md) — c"])
        self.assertIn(copy.name, index[2])

        self.run_sync(home, "link")  # idempotent
        self.assertEqual(len(list(merged.glob("b-from-*.md"))), 1)

    def test_sync_shares_memory_between_machines(self):
        a, b = self.machine("a"), self.machine("b")
        self.memory(a, a / "proj", {"MEMORY.md": "- [x](x.md) — from a\n", "x.md": "X\n"})
        self.memory(b, b / "proj", {"MEMORY.md": "- [y](y.md) — from b\n", "y.md": "Y\n"})
        self.memory(b, b / "other", {"MEMORY.md": "- [z](z.md) — only on b\n", "z.md": "Z\n"})

        self.run_sync(a, "sync")
        self.run_sync(b, "sync")
        self.run_sync(a, "sync")

        for home in (a, b):
            folder = home / ".claude/projects" / sanitize(home / "proj") / "memory"
            self.assertEqual(sorted(p.name for p in folder.iterdir()), ["MEMORY.md", "x.md", "y.md"])
            self.assertEqual(
                sorted((folder / "MEMORY.md").read_text().splitlines()),
                ["- [x](x.md) — from a", "- [y](y.md) — from b"],
            )
        # A project that only machine b has is linked on machine a, under a's home.
        other = a / ".claude/projects" / sanitize(a / "other") / "memory"
        self.assertEqual((other / "z.md").read_text(), "Z\n")
        self.assertIn("ok: up to date", self.run_sync(b, "sync").stdout + self.run_sync(a, "status").stdout)


    def test_git_projects_share_memory_wherever_they_are(self):
        a, b = self.machine("a"), self.machine("b")
        self.repo(a / "Lab/x", "git@github.com:Me/x.git")
        self.memory(a, a / "Lab/x", {"MEMORY.md": "- [x](x.md) — from a\n", "x.md": "X\n"})
        self.run_sync(a, "sync")
        self.assertEqual(sorted(p.name for p in (a / "vault/projects").iterdir()), ["git-github.com-Me-x"])

        # On b the repository is elsewhere and was never opened: syncing links its checkout.
        main = self.repo(b / "work/x-checkout", "https://github.com/Me/x")
        self.run_sync(b, "sync")
        folder = b / ".claude/projects" / sanitize(main) / "memory"
        self.assertEqual((folder / "x.md").read_text(), "X\n")

        # A clone outside the home folder is linked when a session opens it, here from a
        # worktree: the project folder is the main checkout's, the one Claude Code uses.
        outside = self.repo(self.base / "elsewhere/x", "git@github.com:Me/x")
        self.git("worktree", "add", "-q", str(self.base / "wt/feature"), cwd=outside)
        (self.base / "wt/feature/sub").mkdir()
        hook_input = '{"session_id": "s", "cwd": "%s", "hook_event_name": "SessionStart"}' % (self.base / "wt/feature/sub")
        self.run_sync(b, "kick", stdin=hook_input)
        self.assertEqual((b / ".claude/projects" / sanitize(outside) / "memory/x.md").read_text(), "X\n")
        self.assertFalse((b / ".claude/projects" / sanitize(self.base / "wt/feature")).exists())

        remotes = ["lp:launchpad", "git+ssh://me@git.launchpad.net/launchpad", "https://git.launchpad.net/launchpad/"]
        for n, remote in enumerate(remotes):
            path = b / "lp" / str(n)
            self.repo(path, remote)
            self.run_sync(b, "link", str(path))
            self.assertEqual(self.link_of(b, path).name, "git-git.launchpad.net-launchpad")

    def test_moves_a_project_from_its_path_key_to_its_git_key(self):
        home = self.machine("a")
        self.memory(home, home / "proj", {"MEMORY.md": "- [p](p.md) — p\n", "p.md": "P\n"})
        self.run_sync(home, "link")
        self.assertEqual(self.link_of(home, home / "proj").name, "home-proj")

        self.repo(home / "proj", "git@github.com:me/proj.git")
        self.run_sync(home, "link")

        projects = home / "vault/projects"
        self.assertEqual(sorted(p.name for p in projects.iterdir()), ["git-github.com-me-proj"])
        self.assertEqual((projects / "git-github.com-me-proj/p.md").read_text(), "P\n")
        self.assertEqual(self.link_of(home, home / "proj"), projects / "git-github.com-me-proj")

        # A project whose folder disappears keeps its git key rather than moving back.
        shutil.rmtree(home / "proj")
        self.run_sync(home, "link")
        self.assertEqual(self.link_of(home, home / "proj"), projects / "git-github.com-me-proj")


if __name__ == "__main__":
    unittest.main()
