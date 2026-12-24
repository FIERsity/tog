"""Regression tests for the installer. All exchanges run inside temporary directories."""

import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import install


class InstallTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root / "Tog.app"
        self.build = self.root / "candidate" / "Tog.app"
        for folder, version in [(self.app, "old"), (self.build, "new")]:
            folder.mkdir(parents=True)
            (folder / "version").write_text(version)
        paths = patch.multiple(install, APP=self.app, DATA=self.root, BACKUPS=self.root / "backups")
        paths.start()
        self.addCleanup(paths.stop)

    def test_stale_pid_is_ignored(self):
        (self.root / "status.json").write_text(json.dumps({"accessibility": True, "pid": 21}))
        with patch.object(install, "instances", return_value={32: self.app}):
            self.assertEqual(install.status(), {})

    def test_different_signer_blocked_before_stop(self):
        with patch.object(install, "verify", side_effect=["new", "old", "new"]), \
                patch.object(install, "stop") as stop:
            with self.assertRaisesRegex(SystemExit, "identity changed"):
                install.install(self.build, None)
            stop.assert_not_called()
            self.assertEqual((self.app / "version").read_text(), "old")

    def test_failed_upgrade_rolls_back(self):
        def fail(keep_access):
            self.assertTrue(keep_access)
            self.assertEqual((self.app / "version").read_text(), "new")
            raise SystemExit("unavailable")

        with patch.object(install, "verify"), patch.object(install, "check_upgrade"), \
                patch.object(install, "instances", side_effect=[{21: self.app}, {}]), \
                patch.object(install, "stop"), patch.object(install, "archive"), \
                patch.object(install, "status", return_value={"accessibility": True}), \
                patch.object(install, "launch", side_effect=fail), \
                patch.object(install.subprocess, "run") as restart:
            with self.assertRaisesRegex(SystemExit, "unavailable"):
                install.install(self.build, None)
            restart.assert_called_once_with(["/usr/bin/open", "-g", self.app], check=True)
            self.assertEqual((self.app / "version").read_text(), "old")
            self.assertEqual((self.build / "version").read_text(), "new")


if __name__ == "__main__":
    unittest.main()
