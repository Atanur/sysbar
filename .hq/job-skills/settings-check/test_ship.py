#!/usr/bin/env python3
"""scripts/ship.sh with fake commands: python3 .hq/job-skills/settings-check/test_ship.py

A copy of ship.sh runs in a temporary directory. PATH holds only fakes and a few text and file tools,
so no real git, gh, npx, xcrun, codesign or swift can start, and no Sysbar is opened or quit."""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SHIP = Path(__file__).resolve().parents[3] / "scripts/ship.sh"
REAL_TOOLS = ("bash", "cat", "cp", "dirname", "env", "grep", "mkdir", "mktemp", "rm", "sed")
LOG = 'echo "${0##*/} $*" >> "$FAKE_LOG"\n'
GIT = LOG + """case "$*" in
  "describe "*) echo v1.0.0 ;;
  "log "*) echo "feat: something new" ;;
  "rev-parse --abbrev-ref HEAD") echo main ;;
  "rev-parse v"*) exit 1 ;;
  "rev-parse "*) cat "$FAKE_STATE/head" ;;
  "status --porcelain") cat "$FAKE_STATE/status" ;;
esac
"""
BUNDLE = 'echo "bundle.sh identity=${DEV_SIGN_IDENTITY:-}" >> "$FAKE_LOG"\n'
OUTWARD = ("release.sh", "git add", "git commit", "git tag", "git push", "gh release", "gh repo", "npx", "xcrun")
CONFIG = "SIGN_IDENTITY=fake-release\nDEV_SIGN_IDENTITY=fake-dev\n"


class Ship(unittest.TestCase):
    def setUp(self):
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        self.root = Path(holder.name)
        self.repo, self.bin = self.root / "repo", self.root / "bin"
        self.log = self.root / "log"
        self.log.touch()
        (self.root / "head").write_text("c0ffee\n")
        (self.root / "status").touch()
        self.config(CONFIG)
        for tool in REAL_TOOLS:
            self.bin.mkdir(exist_ok=True)
            (self.bin / tool).symlink_to(shutil.which(tool, path="/bin:/usr/bin"))
        for name in ("swift", "npx", "xcrun", "cua-driver"):
            self.fake(self.bin / name, LOG)
        self.fake(self.bin / "gh", LOG + '[[ "$1" != api ]] || echo someone\n')
        self.fake(self.bin / "git", GIT)
        self.fake(self.bin / "codesign", LOG + "echo TeamIdentifier=FAKETEAM\n")
        self.fake(self.bin / "python3", LOG + 'exec "%s" "$@"\n' % sys.executable)
        for name in ("changelog.py", "strings.py", "release.sh"):
            self.fake(self.repo / "scripts" / name, LOG)
        self.fake(self.repo / "scripts/bundle.sh", BUNDLE)
        shutil.copy(SHIP, self.repo / "scripts/ship.sh")
        self.checker(0)
        cask = self.repo / "packaging/homebrew/Casks/sysbar.rb"
        cask.parent.mkdir(parents=True)
        cask.touch()

    def fake(self, path, body):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/bash\n" + body)
        path.chmod(0o755)

    def config(self, text):
        path = self.root / "home/.config/sysbar/release.env"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def checker(self, status):
        path = self.repo / ".hq/job-skills/settings-check/check.py"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("import sys\nsys.exit(%d)\n" % status)

    def ship(self, *args, answer=""):
        env = {"PATH": str(self.bin), "HOME": str(self.root / "home"), "TMPDIR": str(self.root),
               "FAKE_LOG": str(self.log), "FAKE_STATE": str(self.root)}
        done = subprocess.run(["/bin/bash", str(self.repo / "scripts/ship.sh"), *args], input=answer, env=env,
                              cwd=self.repo, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
        self.calls = self.log.read_text().splitlines()
        return done.returncode, done.stdout

    def at(self, start):
        found = [n for n, call in enumerate(self.calls) if call.startswith(start)]
        self.assertEqual(len(found), 1, "%s in %s" % (start, self.calls))
        return found[0]

    def assert_nothing_released(self):
        self.assertEqual([c for c in self.calls if c.startswith(OUTWARD)], [])

    def test_steps_run_in_order_and_yes_keeps_the_check(self):
        code, out = self.ship("--publish", "--yes")
        self.assertEqual(code, 0, out)
        order = [self.at(s) for s in ("swift test", "bundle.sh identity=fake-dev",
                                      "python3 .hq/job-skills/settings-check/check.py run",
                                      "release.sh 1.0.1", "git push --follow-tags", "gh release create", "npx")]
        self.assertEqual(order, sorted(order))
        self.assertLess(out.index("The installed Sysbar quits"), out.index("is out:"))

    def test_wrong_page_stops_before_the_question_and_publication(self):
        self.checker(1)
        for args in (["--publish"], ["--publish", "--yes"]):
            with self.subTest(args):
                self.log.write_text("")
                code, out = self.ship(*args, answer="y\n")
                self.assertNotEqual(code, 0)
                self.at("python3 .hq/job-skills/settings-check/check.py run")
                self.assert_nothing_released()
                self.assertIn("Stopped while: checking the settings pages.", out)
                self.assertIn("Nothing was published", out)
                self.assertNotIn("stay done", out)

    def test_failed_beta_build_stops_before_the_check(self):
        self.fake(self.repo / "scripts/bundle.sh", BUNDLE + "exit 1\n")
        code, out = self.ship("--publish", "--yes")
        self.assertNotEqual(code, 0)
        self.assertFalse([c for c in self.calls if "check.py" in c])
        self.assert_nothing_released()
        self.assertIn("Nothing was published", out)

    def test_question_comes_after_the_check(self):
        code, out = self.ship("--publish", answer="n\n")
        self.assertEqual(code, 1)
        self.assertIn("Cancelled", out)
        self.at("python3 .hq/job-skills/settings-check/check.py run")
        self.assert_nothing_released()

    def test_changed_repository_after_the_check_stops(self):
        for change in ('echo " M docs/index.html" > "$FAKE_STATE/status"\n', 'echo beef > "$FAKE_STATE/head"\n'):
            with self.subTest(change):
                (self.root / "head").write_text("c0ffee\n")
                (self.root / "status").write_text("")
                self.fake(self.repo / "scripts/bundle.sh", BUNDLE + change)
                code, out = self.ship("--publish", "--yes")
                self.assertEqual(code, 1)
                self.assertIn("The repository changed", out)
                self.assert_nothing_released()

    def test_failure_during_the_release_keeps_the_old_message(self):
        self.fake(self.repo / "scripts/release.sh", LOG + "exit 1\n")
        code, out = self.ship("--publish", "--yes")
        self.assertNotEqual(code, 0)
        self.assertIn("stay done", out)

    def test_plan_names_a_missing_identity_and_driver(self):
        self.config("SIGN_IDENTITY=fake-release\n")
        (self.bin / "cua-driver").unlink()
        for args in ([], ["--publish", "--yes"]):
            with self.subTest(args):
                code, out = self.ship(*args)
                self.assertEqual(code, 1)
                listed = out.split("Not ready:")[1]
                self.assertIn("DEV_SIGN_IDENTITY is not set", listed)
                self.assertIn("cua-driver is not installed", listed)
                self.assertFalse([c for c in self.calls if c.startswith(("swift", "bundle.sh"))])

    def test_plan_runs_nothing_when_ready(self):
        code, out = self.ship()
        self.assertEqual(code, 0, out)
        self.assertIn("Ready.", out)
        self.assertFalse([c for c in self.calls if c.startswith(("swift", "bundle.sh", "python3"))])
        self.assert_nothing_released()


if __name__ == "__main__":
    unittest.main()
