"""Release policy. Only the protected-tag draft job is allowed to write to GitHub."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess

from privacy import ROOT, archive_digest, require

REPO = "touka2014/MaskBar"
ZIP = "MaskBar-macOS-universal.zip"
SUMS = "SHA256SUMS.txt"
NUMBER = r"(?:0|[1-9][0-9]*)"
TAG = re.compile(rf"v({NUMBER}\.{NUMBER}\.{NUMBER})(?:-(alpha|beta|rc)\.[1-9][0-9]*)?")
API = "repos/" + REPO + "/releases"


def metadata(info, changelog, tag):
    match = TAG.fullmatch(tag)
    require(match and match[1] == info["CFBundleShortVersionString"], "Invalid or mismatched release tag")
    build = info["CFBundleVersion"]
    require(isinstance(build, str) and re.fullmatch("[1-9][0-9]*", build), "Invalid build number")
    sections = re.split(r"(?m)(?=^## )", changelog)
    entries = [s.strip() for s in sections if re.match(rf"^## {re.escape(tag)}(?:[ \t]|$)", s.split("\n")[0])]
    require(len(entries) == 1, "Expected one exact changelog entry")
    body = entries[0]
    require(re.findall(r"(?m)^\*\*Build (\d+) · .+\*\*$", body) == [build], "Missing or mismatched changelog build")
    require(body.count("\n### English\n") == body.count("\n### 简体中文\n") == 1, "Missing release translation")
    return body, match[2] is not None


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def trusted_tag(tag):
    ref = "refs/tags/" + tag
    require(os.getenv("GITHUB_REPOSITORY") == REPO and os.getenv("GITHUB_EVENT_NAME") == "push"
            and os.getenv("GITHUB_REF") == ref and os.getenv("GITHUB_REF_PROTECTED") == "true",
            "Only a protected release tag in the upstream repository can publish")
    head = git("rev-parse", "HEAD")
    require(head == os.environ["GITHUB_SHA"] == git("rev-parse", ref + "^{commit}"), "Wrong checkout")
    refs = {name: oid for oid, name in (line.split() for line in
            git("ls-remote", "origin", ref, ref + "^{}", "refs/heads/main").splitlines())}
    require(refs.get(ref) == git("rev-parse", ref) and refs.get(ref + "^{}", refs.get(ref)) == head,
            "Remote release tag changed")
    require(refs.get("refs/heads/main") == git("rev-parse", "origin/main"), "Remote main changed, retry")
    subprocess.run(["git", "merge-base", "--is-ancestor", head, "origin/main"], cwd=ROOT, check=True)
    return head


def release_notes(body, tag, sha):
    # Markdown relative links in a release do not use the source tree as their base.
    base = f"https://github.com/{REPO}/blob/{sha}/"
    for page in ("README.md", "README.zh-CN.md"):
        body = body.replace("](" + page + ")", "](" + base + page + ")")
    return f"""{body}

---

### Verify the download · 核验下载

Ad-hoc signed, without Apple notarization. Verify both files before opening.
应用采用临时签名，未经 Apple 公证。请在打开前验证两个文件。

```sh
(
  set -eu
  for file in {ZIP} {SUMS}; do
    gh attestation verify "$file" -R {REPO} \\
      --signer-workflow {REPO}/.github/workflows/release.yml \\
      --source-ref refs/tags/{tag} --source-digest {sha} --deny-self-hosted-runners
  done
  shasum -a 256 {ZIP} | cmp - {SUMS}
)
```"""


def gh(*args, data=None):
    return subprocess.check_output(["gh", *args], input=data)


def pages(path):
    # A permission or network failure must never be interpreted as an empty list.
    batches = json.loads(gh("api", "--paginate", "--slurp", path + "?per_page=100"))
    require(isinstance(batches, list) and batches and all(isinstance(page, list) for page in batches),
            "Unexpected GitHub list response")
    return [item for page in batches for item in page]


def find_release(tag):
    matches = [r for r in pages(API) if r["tag_name"] == tag]
    require(len(matches) <= 1, "Ambiguous releases for this tag")
    return matches[0] if matches else None


def check_draft(release, tag, prerelease, notes):
    require(release["tag_name"] == tag and release["draft"] is True and not release.get("immutable"),
            "Refusing to change a published release")
    require(release["prerelease"] is prerelease and release["name"] == "MaskBar " + tag
            and release["body"].replace("\r\n", "\n").strip() == notes.strip(),
            "Review the existing draft before retrying")
    require(type(release["id"]) is int and release["id"] > 0, "Invalid release ID")
    return release["id"]


def missing_assets(assets, expected):
    missing = dict(expected)
    for item in assets:
        name = item["name"]
        require(name in missing and item["state"] == "uploaded"
                and item.get("digest") == "sha256:" + missing.pop(name),
                "Unexpected, incomplete or conflicting draft asset. Review manually.")
    return missing


def verify(folder, tag, head):
    require(TAG.fullmatch(tag) and re.fullmatch("[0-9a-f]{40}", head), "Expected an exact tag and commit")
    require({p.name for p in folder.iterdir()} == {ZIP, SUMS}, "Unexpected release inputs")
    expected = {ZIP: archive_digest(folder, "universal"), SUMS: hashlib.sha256((folder / SUMS).read_bytes()).hexdigest()}
    for name in expected:
        gh("attestation", "verify", str(folder / name), "-R", REPO, "--deny-self-hosted-runners",
           "--signer-workflow", REPO + "/.github/workflows/release.yml",
           "--source-ref", "refs/tags/" + tag, "--source-digest", head)
    return expected


def publish(folder, tag, prerelease, notes):
    expected = verify(folder, tag, trusted_tag(tag))
    draft = find_release(tag)
    if draft is None:
        trusted_tag(tag)
        gh("release", "create", tag, "--repo", REPO, "--verify-tag", "--draft",
           "--prerelease=" + str(prerelease).lower(), "--title", "MaskBar " + tag, "--notes-file", "-",
           data=notes.encode())
        draft = find_release(tag)
    require(draft is not None, "Cannot find created draft")
    rid = check_draft(draft, tag, prerelease, notes)
    path = f"{API}/{rid}"

    def remaining():
        assets = pages(path + "/assets")
        current = json.loads(gh("api", path))
        require(check_draft(current, tag, prerelease, notes) == rid, "Draft ID changed")
        return missing_assets(assets, expected)

    # Address the draft by immutable numeric ID. Never delete, replace, edit or publish.
    for name in expected:
        trusted_tag(tag)
        if name in remaining():
            content = (folder / name).read_bytes()
            require(hashlib.sha256(content).hexdigest() == expected[name], "Artifact changed before upload")
            url = f"https://uploads.github.com/{path}/assets?name={name}"
            gh("api", "--method", "POST", url, "-H", "Content-Type: application/octet-stream",
               "-H", f"Content-Length: {len(content)}",
               "--input", "-", data=content)
    require(not remaining(), "Incomplete draft")
    print("Draft ready for manual review.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["validate", "draft", "verify"])
    parser.add_argument("folder", nargs="?", type=Path)
    parser.add_argument("tag", nargs="?")
    parser.add_argument("commit", nargs="?")
    args = parser.parse_args()
    info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
    tagged = os.getenv("GITHUB_REF_TYPE") == "tag"
    if args.action == "verify":
        require(args.folder and args.tag and args.commit, "Expected folder, tag and commit")
        tag = args.tag
    else:
        require(not args.tag and not args.commit, "Unexpected arguments")
        tag = os.environ["GITHUB_REF_NAME"] if tagged else "v" + info["CFBundleShortVersionString"]
    body, prerelease = metadata(info, (ROOT / "CHANGELOG.md").read_text(encoding="utf-8"), tag)
    if args.action == "verify":
        verify(args.folder, tag, args.commit)
    elif args.action == "draft":
        require(tagged and args.folder, "Expected a release tag and verified artifacts")
        publish(args.folder, tag, prerelease, release_notes(body, tag, trusted_tag(tag)))
    elif os.getenv("GITHUB_EVENT_NAME") == "push":
        trusted_tag(tag)
    print("Validated", tag, "Build", info["CFBundleVersion"])


if __name__ == "__main__":
    main()
