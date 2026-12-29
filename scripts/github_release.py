"""Prepare or publish a manual-download GitHub release without touching the Sparkle feed."""

import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist"
REPO = "eddysaynun/NotchPilot"


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def api(path, *options):
    return json.loads(output("gh", "api", f"repos/{REPO}/{path}", *options))


def publish(tag, version, notes, files):
    sha = output("git", "rev-parse", "HEAD")
    if os.environ.get("GITHUB_SHA", sha) != sha or api("commits/main")["sha"] != sha:
        raise SystemExit("Release must use the latest commit on main.")
    if output("git", "status", "--porcelain"):
        raise SystemExit("Release requires a clean checkout.")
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true")
    args = parser.parse_args()
    info = plistlib.loads((ROOT / "Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or not build.isdecimal():
        raise SystemExit("Invalid version or build number.")
    tag = f"v{version}"
    dmg = OUT / f"NotchPilot-{version}-arm64-manual.dmg"
    checksum = OUT / f"{dmg.name}.sha256"
    expected = hashlib.sha256(dmg.read_bytes()).hexdigest()
    if checksum.read_text().strip() != f"{expected}  {dmg.name}":
        raise SystemExit("DMG checksum mismatch.")
    print(f"{tag} ({build}) SHA-256 {expected}", flush=True)
    changes = ROOT / f"docs/releases/{version}.md"
    template = (ROOT / ".github/release-notes.md").read_text()
    notes = OUT / "notes.md"
    notes.write_text(
        template.replace("{{version}}", version)
        .replace("{{build}}", build)
        .replace("{{minimum}}", info["LSMinimumSystemVersion"])
        .replace("{{changes}}", changes.read_text().strip())
    )
    if args.publish:
        publish(tag, version, notes, [dmg, checksum])


if __name__ == "__main__":
    main()
