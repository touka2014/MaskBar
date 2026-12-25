"""Negative tests. Uses synthetic data, no signing keys or user settings."""
from pathlib import Path
import os
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from privacy import ROOT, SCREENSHOTS, WORKFLOWS, collect_sources, export, inspect


class PrivacyChecks(unittest.TestCase):
    def test_sensitive_data(self):
        examples = [
            b"/" + b"Users/Example/test", b"somebody" + b"@example.invalid",
            b"/" + b"Users/Example", b"/" + b"tmp/name", b"/" + b"Volumes/Disk",
            b"C:" + b"\\Users\\Example", b"mail" + b"%40example.invalid",
            b"Apple Distribution" + b": Example", b"Developer ID Installer" + b": Example",
            ("private" + "@example.invalid").encode("utf-16le"),
            b"Apple Development" + b": Test", b"Developer ID Application" + b": Example",
            b"-----BEGIN " + b"OPENSSH PRIVATE KEY-----", b"ghp_" + b"a" * 36,
            b"/private/" + b"var/folders/x/",
        ]
        for index, item in enumerate(examples):
            for payload in (item, b"\0".join(bytes([x]) for x in item)):
                with self.subTest(case=index), self.assertRaises(SystemExit):
                    inspect("sample.png", payload)
        for chunk in (b"zTXt", b"iTXt", b"tEXt"):
            with self.assertRaises(SystemExit):
                inspect("sample.png", b"\x89PNG\r\n\x1a\n" + bytes(4) + chunk + bytes(4))

    def test_reviewed_screenshots(self):
        for name in SCREENSHOTS:
            data = (ROOT / name).read_bytes()
            with self.subTest(name=name):
                inspect(name, data)
                with self.assertRaisesRegex(SystemExit, "unreviewed screenshot"):
                    inspect(name, data[:-1] + bytes([data[-1] ^ 1]))
                with self.assertRaisesRegex(SystemExit, "trailing PNG data"):
                    inspect(name, data + b"extra")
                for kind in (b"eXIf", b"iCCP", b"iTXt", b"tEXt", b"zTXt", b"tIME"):
                    with self.subTest(chunk=kind), self.assertRaisesRegex(SystemExit, "PNG metadata"):
                        inspect(name, data[:-12] + bytes(4) + kind + bytes(4) + data[-12:])

    def test_snapshot_tracks_bytes_and_modes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve() / "source"
            export(root, collect_sources(worktree=True))
            def git(*args):
                subprocess.run(["git", *args], cwd=root, check=True, capture_output=True)
            git("init", "-q")
            git("add", "-f", ".")
            with patch("privacy.ROOT", root):
                snapshot = collect_sources()
                for workflow in WORKFLOWS:
                    git("rm", "--cached", "-q", workflow)
                    with self.assertRaises(SystemExit):
                        collect_sources()
                    git("add", workflow)
                readme = root / "README.md"
                readme.write_bytes(b"changed after audit")
                with self.assertRaises(SystemExit):
                    collect_sources()
                dest = root.parent / "export"
                export(dest, snapshot)
                self.assertEqual((dest / "README.md").read_bytes(), snapshot["README.md"][1])
                readme.write_bytes(snapshot["README.md"][1])
                readme.chmod(0o755)
                with self.assertRaises(SystemExit):
                    collect_sources()
                readme.chmod(0o644)
                (root / ".git/info/exclude").write_text("docs/images/*.png\n")
                for name in ("Sources/MaskBar/Extra.swift", ".github/workflows/extra.yml",
                             "docs/images/unreviewed.png", "private.txt"):
                    path = root / name
                    path.write_bytes(b"untracked")
                    with self.assertRaises(SystemExit):
                        collect_sources()
                    if not name.endswith(".swift"):
                        with self.assertRaises(SystemExit):
                            collect_sources(worktree=True)
                    path.unlink()
                readme.unlink()
                readme.symlink_to("LICENSE")
                with self.assertRaises(SystemExit):
                    collect_sources(worktree=True)

    def test_links_and_unknown_files(self):
        from privacy import package
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp) / "MaskBar.app"
            app.mkdir()
            path = app / "unexpected"
            path.touch()
            with self.assertRaisesRegex(SystemExit, "file list"):
                package(app)
            path.unlink()
            path.symlink_to("missing")
            with self.assertRaisesRegex(SystemExit, "link"):
                package(app)

    def test_fail_closed(self):
        for script in ["build-app.sh", "build-public.sh", "install-local.sh"]:
            with self.subTest(script=script), tempfile.TemporaryDirectory() as tmp:
                env = dict(os.environ, CODESIGN_IDENTITY="invalid", MASKBAR_DEVELOPMENT_SHA1="",
                           DEV_APP_PATH=tmp + "/MaskBar.app", HOME=tmp)
                result = subprocess.run(["zsh", ROOT / "scripts" / script, tmp] if script != "install-local.sh"
                                        else ["zsh", ROOT / "scripts" / script, "--check-only"], env=env,
                                        capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(list(Path(tmp).iterdir()), [])

    def test_failed_launch_restores_previous(self):
        with tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp) / "MaskBar.app"
            stage = Path(tmp) / ".maskbar-install.fixture"
            candidate = stage / "MaskBar.app"
            # Plain files model two versions. The Swift test injects an error in memory.
            (stage / "previous").mkdir(parents=True)
            dest.write_bytes(b"original")
            candidate.write_bytes(b"replacement")
            result = subprocess.run(["swift", "-D", "MASKBAR_TEST_ROLLBACK", ROOT / "scripts/Install.swift",
                                     stage, dest, "fixture", "temporary"], capture_output=True, timeout=45)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(b"Simulated launch failure", result.stdout)
            self.assertEqual(dest.read_bytes(), b"original")
            self.assertEqual(candidate.read_bytes(), b"replacement")
            self.assertFalse((stage / "previous/MaskBar.app").exists())


if __name__ == "__main__":
    unittest.main()
