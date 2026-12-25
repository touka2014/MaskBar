"""MaskBar release checks. Read regular files only and never copy Finder metadata."""
import argparse
import hashlib
import io
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "Resources/MaskBar_MaskBarCore.bundle"
FILES = {
    "Info.plist", "_CodeSignature/CodeResources", "MacOS/MaskBar",
    "Resources/LICENSE", "Resources/AppIcon.icns", "Resources/MaskBarIcon.png",
    f"{BUNDLE}/Info.plist",
    *(f"{BUNDLE}/{lang}.lproj/Localizable.strings" for lang in ("zh-hans", "en", "ja", "ko")),
}
TOP = {".gitignore", "LICENSE", "Package.swift", "README.md", "README.zh-CN.md",
       "CHANGELOG.md", "Resources/Info.plist",
       "Resources/MaskBarIcon.png", "Resources/release_signers"}
TOOLS = {"scripts/" + tool for tool in (
    "Benchmark.swift", "Install.swift", "assemble-app.sh", "benchmark.sh", "build-app.sh",
    "build-icon.sh", "build-public.sh", "check-navigation.swift", "check-privacy.py",
    "check-publication.sh", "check-reconstruction.sh", "dev-run.sh", "install-local.sh",
    "privacy.py", "prove.py", "publication.zsh", "test.sh", "architecture.zsh",
    "release.py", "check-release.py", "proof-requirements.txt",
)}
WORKFLOWS = {".github/workflows/ci.yml", ".github/workflows/release.yml"}
# Review visible content as well as metadata before replacing a screenshot.
# Pin the sanitized PNG bytes so a raw capture cannot silently take its place.
SCREENSHOTS = {
    "docs/images/en-alias.png": "81d2c17f9729e4e4e7b1f515e6434ae21afdfbe0e41eced4ceaf2c0e941c5d6f",
    "docs/images/en-app-rules.png": "b8901fe60de1f55f699b7ba6bfd211b5091b0a2bfd5e19e97b283e65642c57c6",
    "docs/images/en-blank.png": "550c4c74a036afde27f9199ce1d788d47d373a8045fa422842fd46c309be1797",
    "docs/images/en-original.png": "dae524127c35f75d4f8f50b39b593c5102a895307c7dd743dba3aa0ac4bb59a3",
    "docs/images/en-settings.png": "7b2e7ea4a1737ee003b157a58256afd5dac89d60f62ffd5059f9fc08c2921295",
    "docs/images/zh-CN-alias.png": "ed1dac8a1b9a70fec2127e2d750ae16d798d9661e96c73b2c08b0aced03e9e00",
    "docs/images/zh-CN-app-rules.png": "7c5ec0f25a24960497787d2afc24ecef0ad04f930b61268b41b0621f379bd84b",
    "docs/images/zh-CN-blank.png": "26d53e5cea9faa459c30c133b2d5fb68289a64fe1f703c4018adba6ea499da11",
    "docs/images/zh-CN-original.png": "f7758a847d4967ede195b1b4dada87247f4df1534fd18f84b24073eeb09fdffb",
    "docs/images/zh-CN-settings.png": "27b835cb62d05446d98b2614556ce0b4f1125ed609b948e836c7c27024cd4441",
}
SOURCE = re.compile(r"(?:Sources|Tests)/[\w.-]+/(?:[\w.-]+\.swift|Resources/[\w-]+\.lproj/Localizable\.strings)")
# Report the reason, never the matched personal value.
PATTERNS = {
    "user directory": rb"(?i)/(?:Users|home|Volumes|tmp|var/(?:folders|tmp))/[^/\s]+|[a-z]:[\\/]Users[\\/]",
    "email": rb"(?i)[\w.+-]{1,100}(?:@|%40)[\w.-]{1,255}(?:\.|%2e)[a-z]{2,}",
    "personal signing identity": rb"(?:Apple (?:Development|Distribution)|Developer ID (?:Application|Installer)): [^\s]",
    "private key or token": rb"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[\w]{40,}",
}


def require(ok, problem):
    if not ok:
        raise SystemExit(problem)


def inspect(name, data):
    raw = data
    data = raw.replace(b"\x00", b"")
    for directory in [Path.home(), ROOT]:
        require(os.fsencode(directory) + b"/" not in data, f"{name}: local path")
    for label, pattern in PATTERNS.items():
        require(not re.search(pattern, data), f"{name}: {label}")
    if name.endswith((".icns", ".png")):
        data = raw
        screenshot = name in SCREENSHOTS
        if screenshot:
            require(data.startswith(b"\x89PNG\r\n\x1a\n"), f"{name}: expected PNG")
        # This icon has only colour space and dimensions in its EXIF IFDs.
        # Reject other EXIF schemas and free-form PNG text, including compressed text.
        for match in re.finditer(rb"\x89PNG\r\n\x1a\n", data):
            pos = match.end()
            while True:
                size = int.from_bytes(data[pos:pos+4], "big")
                kind = data[pos+4:pos+8]
                block = data[pos+8:pos+8+size]
                pos += size + 12
                require(pos <= len(data) and kind not in (b"tEXt", b"zTXt", b"iTXt"), f"{name}: PNG metadata")
                if screenshot:
                    require(kind in (b"IHDR", b"IDAT", b"IEND"), f"{name}: PNG metadata")
                if kind == b"eXIf":
                    template = ("4d4d002a00000008000187690004000000010000001a000000000003"
                                "a00100030000000100010000a002000400000001........a003000400000001........00000000")
                    require(re.fullmatch(template, block.hex()), f"{name}: unexpected EXIF metadata")
                if kind == b"IEND":
                    if screenshot:
                        require(size == 0 and pos == len(data), f"{name}: trailing PNG data")
                    break
        if screenshot:
            require(hashlib.sha256(raw).hexdigest() == SCREENSHOTS[name], f"{name}: unreviewed screenshot")


def architectures(arch):
    require(arch in ("arm64", "x86_64", "universal"), "Invalid architecture")
    return ["arm64", "x86_64"] if arch == "universal" else [arch]


def archive_digest(folder, arch):
    archive = folder / f"MaskBar-macOS-{arch}.zip"
    manifest = folder / "SHA256SUMS.txt"
    for item in (archive, manifest):
        require(not item.is_symlink() and item.is_file() and item.stat().st_size > 0, "Missing or linked artifact")
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    require(manifest.read_bytes() == f"{digest}  {archive.name}\n".encode(), "Unexpected checksum manifest")
    return digest


def extract(folder, arch, dest):
    # Do not pass a downloaded manifest to a file-reading utility or extract arbitrary ZIP paths.
    architectures(arch)
    archive_digest(folder, arch)
    expected = {"MaskBar.app/Contents/" + name for name in FILES}
    with zipfile.ZipFile(folder / f"MaskBar-macOS-{arch}.zip") as zipped:
        require(len(zipped.namelist()) == len(expected) and set(zipped.namelist()) == expected, "Unexpected ZIP entries")
        require(not zipped.comment, "Unexpected ZIP comment")
        for entry in zipped.infolist():
            mode = 0o755 if entry.filename.endswith("/MacOS/MaskBar") else 0o644
            require(entry.external_attr >> 16 == stat.S_IFREG | mode and not entry.extra and not entry.comment,
                    "Unexpected ZIP metadata")
            path = dest / entry.filename
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as stream:
                stream.write(zipped.read(entry))
            path.chmod(mode)


def package(app, arch=None):
    require(app.name == "MaskBar.app" and not app.is_symlink(), "Unexpected app path")
    entries = {}
    for path in app.rglob("*"):
        require(not path.is_symlink(), "Unexpected link in bundle")
        if path.is_dir():
            continue
        require(path.is_file(), "Unexpected bundle entry")
        entries[path.relative_to(app).as_posix()] = path
    require(set(entries) == {"Contents/" + item for item in FILES}, "Unexpected bundle file list")
    executable = app / "Contents/MacOS/MaskBar"
    slices = subprocess.check_output(["/usr/bin/lipo", "-archs", executable], text=True).split()
    require(slices and sorted(slices) == architectures(arch or os.getenv("MASKBAR_ARCH") or os.uname().machine),
            "Unexpected Mach-O architecture set")
    subprocess.run(["/usr/bin/codesign", "--verify", "--all-architectures", "--strict", "--deep", app], check=True)
    for cpu in slices:
        sig = subprocess.check_output(["/usr/bin/codesign", "-dvv", "--arch", cpu, app], stderr=subprocess.STDOUT)
        require(b"Signature=adhoc" in sig.splitlines() and b"Authority=" not in sig and b"TeamIdentifier=not set" in sig,
                "Expected ad-hoc signature on every architecture")
    # Recreate every ZIP entry from bytes to exclude resource forks, xattrs, UID and timestamps.
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, path in sorted(entries.items()):
            data = path.read_bytes()
            inspect(name, data)
            item = zipfile.ZipInfo("MaskBar.app/" + name)
            item.external_attr = (stat.S_IFREG | (0o755 if name == "Contents/MacOS/MaskBar" else 0o644)) << 16
            archive.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED)
    return buf.getvalue()


def collect_sources(worktree=False):
    def git(*args, data=None):
        return subprocess.check_output(["git", *args], cwd=ROOT, input=data)

    fixed = TOP | TOOLS | WORKFLOWS | set(SCREENSHOTS)
    index = {}
    for row in git("ls-files", "--stage", "-z").split(b"\0")[:-1]:
        header, name = row.decode().split("\t", 1)
        mode, oid, stage = header.split()
        require(stage == "0" and mode in ("100644", "100755"), "Unmerged or non-regular index entry")
        index[name] = (int(mode, 8) & 0o777, oid)

    others = set(git("ls-files", "-z", "--others", "--exclude-standard").decode().split("\0")[:-1])
    # A global ignore rule cannot hide extra build inputs, workflows or captures.
    raw = git("ls-files", "-z", "--others", "--", "Sources", "Tests", "Resources", ".github", "scripts", "docs/images")
    others.update(n for n in raw.decode().split("\0")[:-1]
                  if Path(n).name != ".DS_Store" and not re.fullmatch(r"scripts/__pycache__/[^/]+\.pyc", n))
    require(worktree or not others, "Untracked inputs. Review the worktree before publishing.")
    files = set(index) | others
    require(fixed <= files, "Missing required publication files")
    require(all(any(n.startswith(prefix) and n.endswith(".swift") for n in files)
                for prefix in ("Sources/MaskBar/", "Sources/MaskBarCore/", "Tests/MaskBarCoreTests/")),
            "Missing Swift sources")
    snapshot = {}
    for name in sorted(files):
        require(name in fixed or SOURCE.fullmatch(name), "Unexpected source path. Inspect the checkout locally.")
        src = ROOT / name
        require(src.resolve() == src and src.is_file(), "Missing file or source symlink")
        mode = 0o755 if src.stat().st_mode & stat.S_IXUSR else 0o644
        data = src.read_bytes()
        if not worktree:
            require((mode, git("hash-object", "--stdin", data=data).decode().strip()) == index[name],
                    "Worktree differs from the reviewed index")
        inspect(name, data)
        snapshot[name] = (mode, data)
    return snapshot


def export(dest, snapshot):
    require(not dest.exists() and not dest.is_symlink(), "Choose a new source directory")
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        root = Path(tmp) / "MaskBar"
        for name, (mode, data) in snapshot.items():
            dst = root / name
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(data)
            dst.chmod(mode)
        root.rename(dest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    for action in ("audit", "export", "package", "check", "extract"):
        cmd = commands.add_parser(action)
        if action in ("audit", "export"):
            cmd.add_argument("--worktree", action="store_true", help="Local review only, include unstaged inputs")
            if action == "export":
                cmd.add_argument("dest", type=Path)
        elif action == "extract":
            cmd.add_argument("folder", type=Path)
            cmd.add_argument("dest", type=Path)
        else:
            cmd.add_argument("app", type=Path)
            cmd.add_argument("zip", type=Path)
    args = parser.parse_args()
    if args.action in ("audit", "export"):
        require(not args.worktree or not os.getenv("GITHUB_ACTIONS"), "Worktree preview disabled on GitHub")
        snapshot = collect_sources(args.worktree)
        if args.action == "export":
            export(args.dest, snapshot)
        print("Worktree preview" if args.worktree else "Index audit", "passed for", len(snapshot), "files.")
    elif args.action == "extract":
        require(not args.dest.exists() and not args.dest.is_symlink(), "Expected a fresh extraction directory")
        extract(args.folder, os.getenv("MASKBAR_ARCH") or os.uname().machine, args.dest)
    else:
        payload = package(args.app)
        if args.action == "package":
            with args.zip.open("xb") as stream:
                stream.write(payload)
        else:
            require(payload == args.zip.read_bytes(), "ZIP does not match the checked bundle")
        print("Ad-hoc signature, architecture, bundle and ZIP privacy checks passed.")
