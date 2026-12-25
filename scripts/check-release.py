"""Offline release properties. Never invoke GitHub or read a signing key."""
import hashlib
import contextlib
import io
import itertools
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import release as r
from privacy import ROOT, archive_digest, architectures


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        self.info = {"CFBundleShortVersionString": "0.6.0", "CFBundleVersion": "18"}
        self.tag = "v0.6.0"
        self.notes = "## v0.6.0 — Test\n\n**Build 18 · Universal**\n\n### English\n\nOK\n\n### 简体中文\n\n好"
        self.draft = dict(id=4, tag_name=self.tag, name="MaskBar " + self.tag, body=self.notes,
                          draft=True, prerelease=False, immutable=False)

    def test_current_changelog(self):
        info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
        tag = "v" + info["CFBundleShortVersionString"]
        body, pre = r.metadata(info, (ROOT / "CHANGELOG.md").read_text(encoding="utf-8"), tag)
        self.assertFalse(pre)
        notes = r.release_notes(body, tag, "a" * 40)
        self.assertIn("--source-ref refs/tags/" + tag, notes)
        self.assertIn("--deny-self-hosted-runners", notes)
        self.assertNotIn("](README", notes)

    def test_tag_and_changelog_boundaries(self):
        for suffix in ("", "-alpha.1", "-beta.2", "-rc.12"):
            tag = self.tag + suffix
            notes = self.notes.replace(self.tag, tag)
            for unrelated in (self.tag + ".1", self.tag + "0", self.tag + "-rc.8"):
                other = self.notes.replace(self.tag, unrelated)
                for entries in ((notes, other), (other, notes)):
                    self.assertEqual(r.metadata(self.info, "\n\n".join(entries), tag), (notes, bool(suffix)))
                for invalid in (other, notes + "\n" + notes, notes.replace("18", "17"), notes.split("### 简")[0]):
                    with self.assertRaises(SystemExit):
                        r.metadata(self.info, invalid, tag)
        for suffix in ("-", "+build", "-foo", "-rc", "-rc.0", "-rc.01", "-rc.1x", ".2", " ", "\n", "/x", ";echo"):
            tag = self.tag + suffix
            with self.assertRaises(SystemExit):
                r.metadata(self.info, self.notes.replace(self.tag, tag), tag)
        for build in ("0", "-1", "018", "", "1.0", "１８", 18):
            with self.assertRaises(SystemExit):
                r.metadata(dict(self.info, CFBundleVersion=build), self.notes, self.tag)

    def test_trust_boundary(self):
        sha = "a" * 40
        ref = "refs/tags/" + self.tag
        env = dict(GITHUB_SHA=sha, GITHUB_REPOSITORY=r.REPO, GITHUB_EVENT_NAME="push",
                   GITHUB_REF=ref, GITHUB_REF_PROTECTED="true")
        with patch.dict(os.environ, env), patch.object(r, "git") as git, patch.object(r.subprocess, "run") as run:
            for key in env:
                with patch.dict(os.environ, {key: "untrusted"}), self.assertRaises(SystemExit):
                    git.return_value = sha
                    r.trusted_tag(self.tag)
            for remote in (sha, "b"*40, ""):
                listing = f"{remote}\t{ref}\n{sha}\trefs/heads/main" if remote else ""
                git.side_effect = lambda *args: listing if args[0] == "ls-remote" else sha
                if remote == sha:
                    self.assertEqual(r.trusted_tag(self.tag), sha)
                    run.assert_called_once()
                else:
                    with self.assertRaises(SystemExit):
                        r.trusted_tag(self.tag)

    def test_draft_state_matrix(self):
        for draft, pre, locked, changed in itertools.product((False, True), repeat=4):
            record = dict(self.draft, draft=draft, prerelease=pre, immutable=locked)
            if changed:
                record["body"] += "edited"
            for expected in (True, False):
                if draft and expected == pre and not locked and not changed:
                    self.assertEqual(r.check_draft(record, self.tag, expected, self.notes), 4)
                else:
                    with self.assertRaises(SystemExit):
                        r.check_draft(record, self.tag, expected, self.notes)

    def test_idempotent_draft_and_retries(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(r, "trusted_tag", return_value="a"*40):
            folder = Path(tmp)
            digest = hashlib.sha256(b"fixture").hexdigest()
            (folder / r.ZIP).write_bytes(b"fixture")
            (folder / r.SUMS).write_text(f"{digest}  {r.ZIP}\n")
            releases, assets, writes = [], [], []
            def fake(*args, data=None):
                if args[:2] == ("attestation", "verify"):
                    return b""
                if args[:2] == ("release", "create"):
                    self.assertIn("--verify-tag", args)
                    self.assertIn("--draft", args)
                    writes.append("create")
                    releases.append(self.draft)
                elif args[:3] == ("api", "--paginate", "--slurp"):
                    return json.dumps([[], assets if "/assets?" in args[-1] else releases]).encode()
                elif args == ("api", r.API + "/4"):
                    return json.dumps(self.draft).encode()
                elif args[:3] == ("api", "--method", "POST"):
                    name = args[3].split("?name=")[1]
                    self.assertIn("/4/assets?", args[3])
                    self.assertIn("Content-Length: " + str(len(data)), args)
                    writes.append(name)
                    assets.append(dict(name=name, state="uploaded", digest="sha256:" + hashlib.sha256(data).hexdigest()))
                else:
                    self.fail("Unexpected command")
                return b""

            def publish():
                r.publish(folder, self.tag, False, self.notes)

            with patch.object(r, "gh", side_effect=fake), contextlib.redirect_stdout(io.StringIO()):
                publish()
                publish()
                self.assertEqual(writes, ["create", r.ZIP, r.SUMS])
                assets.pop()
                publish()
                self.assertEqual(writes[-1], r.SUMS)
                self.assertEqual(len(writes), 4)
                for invalid in (dict(assets[0], name="old.sig"), dict(assets[0], digest="bad"),
                                dict(assets[0], state="starter"), assets[1]):
                    original = assets[0]
                    assets[0] = invalid
                    with self.assertRaises(SystemExit):
                        publish()
                    assets[0] = original
                self.draft["draft"] = False
                with self.assertRaises(SystemExit):
                    publish()
                releases.append(self.draft)
                with self.assertRaises(SystemExit):
                    publish()
                self.assertEqual(len(writes), 4)
            with patch.object(r, "gh", side_effect=subprocess.CalledProcessError(1, "gh")) as api:
                with self.assertRaises(subprocess.CalledProcessError):
                    r.find_release(self.tag)
                api.assert_called_once()
            with patch.object(r, "gh", side_effect=subprocess.CalledProcessError(1, "gh")) as api:
                with self.assertRaises(subprocess.CalledProcessError):
                    publish()
                self.assertEqual(api.call_args.args[:2], ("attestation", "verify"))
                api.assert_called_once()

    def test_workflow_pins_and_shell_errors(self):
        import re
        for name in ("ci", "release"):
            text = (ROOT / ".github/workflows" / (name + ".yml")).read_text()
            self.assertNotIn("secrets.", text)
            self.assertNotIn("pull_request_target", text)
            self.assertEqual(text.count("uses: actions/checkout@"), text.count("persist-credentials: false"))
            for action in re.findall(r"uses: (?!\./)(\S+)", text):
                self.assertRegex(action, r"^actions/[a-z-]+@[a-f0-9]{40}$")
            for shell in re.findall(r"shell: (zsh .+) \{0\}", text):
                for command in ("false; true", "false | true; true", "print $MASKBAR_UNDEFINED; true"):
                    result = subprocess.run([*shell.split(), "-c", command], env={}, capture_output=True)
                    self.assertNotEqual(result.returncode, 0)

    def test_arch_and_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            for arch in ("arm64", "x86_64", "universal"):
                name = f"MaskBar-macOS-{arch}.zip"
                (folder / name).write_bytes(b"sample")
                sha = hashlib.sha256(b"sample").hexdigest()
                line = f"{sha}  {name}\n"
                for content in (line, line + line, line.replace(name, "../file"), line.upper(), line[:-1], ""):
                    (folder / r.SUMS).write_text(content)
                    if content == line:
                        self.assertEqual(archive_digest(folder, arch), sha)
                    else:
                        with self.assertRaises(SystemExit):
                            archive_digest(folder, arch)
        for arch in ("bad", "../outside", "arm64 ", "UNIVERSAL", "x86", "*"):
            with self.assertRaises(SystemExit):
                architectures(arch)
            with tempfile.TemporaryDirectory() as tmp:
                for args in (["build-app.sh", tmp], ["assemble-app.sh", tmp+"/MaskBar.app", "release"],
                             ["check-publication.sh"], ["build-public.sh", tmp]):
                    result = subprocess.run(["zsh", "scripts/"+args[0], *args[1:]], cwd=ROOT,
                                            env=dict(os.environ, MASKBAR_ARCH=arch), capture_output=True)
                    self.assertEqual(result.returncode, 2)
                self.assertEqual(list(Path(tmp).iterdir()), [])


if __name__ == "__main__":
    unittest.main()
