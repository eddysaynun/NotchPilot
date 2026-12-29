"""Verify, sign and publish a Sparkle update from the release Mac."""

import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
import tempfile
import time
from pathlib import Path

from sign_update import ROOT, sign_release

OUT = ROOT / "dist"
REPO = "eddysaynun/NotchPilot"


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def api(path, *options):
    return json.loads(output("gh", "api", f"repos/{REPO}/{path}", *options))


def check_source():
    if output("git", "branch", "--show-current") != "main":
        raise SystemExit("Release requires main.")
    remote = output("git", "remote", "get-url", "--push", "origin")
    if remote not in {f"git@github.com:{REPO}.git", f"https://github.com/{REPO}.git",
                      f"https://github.com/{REPO}"}:
        raise SystemExit("Expected the NotchPilot GitHub remote.")
    sha = output("git", "rev-parse", "HEAD")
    if os.environ.get("GITHUB_SHA", sha) != sha or api("commits/main")["sha"] != sha:
        raise SystemExit("Release must use the latest commit on main.")
    if output("git", "status", "--porcelain"):
        raise SystemExit("Release requires a clean checkout.")
    return sha


def publish(tag, version, notes, files, sha):
    if check_source() != sha:
        raise SystemExit("Source changed during signing.")
    refs = api(f"git/matching-refs/tags/{tag}")
    if any(ref["ref"] == f"refs/tags/{tag}" for ref in refs):
        raise SystemExit(f"Tag {tag} already exists.")
    releases = api("releases?per_page=100", "--paginate", "--slurp")
    existing = [r for page in releases for r in page if r["tag_name"] == tag]
    if existing:
        if len(existing) != 1 or not existing[0]["draft"] or existing[0]["assets"]:
            raise SystemExit("Refusing to replace an existing release or asset.")
        if existing[0]["target_commitish"] != sha or existing[0]["body"].strip() != (
            ROOT / f"docs/releases/{version}.md"
        ).read_text().strip():
            raise SystemExit("Existing draft must match the source commit and release notes.")
        output("gh", "release", "edit", tag, "--repo", REPO, "--notes-file", notes)
        output("gh", "release", "upload", tag, "--repo", REPO, *files)
    else:
        output("gh", "release", "create", tag, "--repo", REPO, "--draft",
               "--target", sha, "--title", f"NotchPilot {version}", "--notes-file", notes, *files)
    release_id = output(
        "gh",
        "release",
        "view",
        tag,
        "--repo",
        REPO,
        "--json",
        "databaseId",
        "--jq",
        ".databaseId",
    )
    path = f"releases/{release_id}"
    draft = api(path)
    expected = {
        f.name: "sha256:" + hashlib.sha256(f.read_bytes()).hexdigest() for f in files
    }
    if (
        api("commits/main")["sha"] != sha
        or not draft["draft"]
        or draft["tag_name"] != tag
        or draft["target_commitish"] != sha
        or draft["body"].strip() != notes.read_text().strip()
        or {a["name"]: a["digest"] for a in draft["assets"]} != expected
    ):
        raise SystemExit("Draft verification failed. Review it on GitHub.")

    release = api(
        path, "--method", "PATCH", "-F", "draft=false", "-f", "make_latest=true"
    )
    print(release["html_url"], flush=True)
    if release["draft"] or api(f"git/ref/tags/{tag}")["object"]["sha"] != sha:
        raise SystemExit("Check the published release and tag.")
    with tempfile.TemporaryDirectory() as folder:
        for file in files:
            url = f"https://github.com/{REPO}/releases/download/{tag}/{file.name}"
            dest = Path(folder) / file.name
            subprocess.run(
                [
                    "curl",
                    "--fail",
                    "--silent",
                    "--show-error",
                    "--location",
                    "--retry",
                    "4",
                    "--retry-all-errors",
                    "--max-time",
                    "90",
                    url,
                    "-o",
                    dest,
                ],
                check=True,
            )
            if dest.read_bytes() != file.read_bytes():
                raise SystemExit(f"Public download differs: {file.name}")
            print(f"Verified {url}")


def publish_feed(sha, feed, version, url):
    # Only announce a release once its public downloads match the signed files.
    if check_source() != sha:
        raise SystemExit("Release is public, but main changed. Check before publishing the feed.")
    live = ROOT / "updates/appcast.xml"
    live.write_bytes(feed)
    output("git", "commit", "--only", "-m", f"发布 NotchPilot {version} 签名更新清单",
           "--", "updates/appcast.xml")
    output("git", "-c", "core.hooksPath=/dev/null", "push", "origin", "HEAD:main")
    with tempfile.TemporaryDirectory() as folder:
        downloaded = Path(folder) / "appcast.xml"
        for delay in (0, 5, 15, 30, 60, 90, 120):
            time.sleep(delay)
            result = subprocess.run(["curl", "-fsSL", "--max-time", "30", url, "-o", downloaded])
            if result.returncode == 0 and downloaded.read_bytes() == feed:
                print(f"Verified {url}")
                return
    raise SystemExit("Feed was pushed but the public copy has not yet been verified.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true")
    parser.add_argument("--sign", action="store_true", help="Sign without publishing")
    parser.add_argument("--notarized", action="store_true", help="Require Apple notarization")
    args = parser.parse_args()
    info = plistlib.loads((ROOT / "Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or not build.isdecimal():
        raise SystemExit("Invalid version or build number.")
    tag = f"v{version}"
    dmg = OUT / f"NotchPilot-{version}-arm64.dmg"
    checksum = OUT / f"{dmg.name}.sha256"
    expected = hashlib.sha256(dmg.read_bytes()).hexdigest()
    if checksum.read_text().strip() != f"{expected}  {dmg.name}":
        raise SystemExit("DMG checksum mismatch.")
    print(f"{tag} ({build}) SHA-256 {expected}", flush=True)
    changes = ROOT / f"docs/releases/{version}.md"
    template = (ROOT / ".github/release-notes.md").read_text()
    if args.notarized:
        zh = "本版已使用 Developer ID 签名并通过 Apple 公证。"
        en = "Developer ID signed and notarized by Apple."
    else:
        zh = "应用使用本地签名，未经 Developer ID 签名和 Apple 公证。首次安装可能遇到 macOS 安全提示。"
        en = "Ad hoc signed, without Developer ID or Apple notarization. macOS may block initial launch."
    notes = OUT / "notes.md"
    notes.write_text(
        template.replace("{{version}}", version)
        .replace("{{signing_zh}}", zh)
        .replace("{{signing_en}}", en)
        .replace("{{build}}", build)
        .replace("{{minimum}}", info["LSMinimumSystemVersion"])
        .replace("{{changes}}", changes.read_text().strip())
    )
    if not args.publish and not args.sign:
        return
    sha = check_source() if args.publish else None
    summary = changes.read_text().split("## English")[0].strip().splitlines()[1:]
    summary = "\n".join(summary).strip() + "\n\n" + zh
    feed = sign_release(info, dmg, summary, args.notarized).read_bytes()
    if hashlib.sha256(dmg.read_bytes()).hexdigest() != expected:
        raise SystemExit("DMG changed during signing")
    print(f"Signed {dmg.name} and appcast.xml", flush=True)
    if args.publish:
        publish(tag, version, notes, [dmg, checksum], sha)
        publish_feed(sha, feed, version, info["SUFeedURL"])


if __name__ == "__main__":
    main()
