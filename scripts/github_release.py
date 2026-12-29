"""Verify, sign and publish a Sparkle update using an immutable GitHub Actions artifact."""

import argparse
import base64
import hashlib
import json
import os
import plistlib
import re
import subprocess
import tempfile
import time
from pathlib import Path

from sign_update import ROOT, sign_release, verify_key, verify_package

OUT = ROOT / "dist"
REPO = "eddysaynun/NotchPilot"


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def api(path, *options):
    return json.loads(output("gh", "api", f"repos/{REPO}/{path}", *options))


def check_source():
    sha = output("git", "rev-parse", "HEAD")
    expected = {
        "GITHUB_ACTIONS": "true",
        "GITHUB_REPOSITORY": REPO,
        "GITHUB_EVENT_NAME": "workflow_dispatch",
        "GITHUB_REF": "refs/heads/main",
        "GITHUB_SHA": sha,
    }
    if any(os.getenv(k) != v for k, v in expected.items()):
        raise SystemExit("Release requires the main branch of the GitHub Actions workflow.")
    if output("git", "status", "--porcelain") or api("commits/main")["sha"] != sha:
        raise SystemExit("Release requires a clean checkout of the latest main commit.")
    return sha


def current_ci(sha):
    runs = api(f"actions/workflows/ci.yml/runs?branch=main&event=push&head_sha={sha}&per_page=1")
    if not runs["workflow_runs"]:
        raise SystemExit("No push CI for this commit. Wait for CI registration or rerun the original CI.")
    run = runs["workflow_runs"][0]
    if (run["head_sha"], run["head_branch"], run["event"]) != (sha, "main", "push"):
        raise SystemExit("CI does not match the release commit.")
    return run


def require_success(run):
    if run["status"] != "completed" or run["conclusion"] != "success":
        raise SystemExit(f"CI did not succeed: {run['html_url']}")
    return str(run["id"]), str(run["run_attempt"])


def gate():
    sha = check_source()
    if os.getenv("EXPECTED_SHA") and os.environ["EXPECTED_SHA"] != sha:
        raise SystemExit("main moved before dispatch. Review the new commit.")
    run = current_ci(sha)
    print(f"Checking {run['html_url']}", flush=True)
    while run["status"] != "completed":
        time.sleep(20)
        run = current_ci(sha)
    run_id, attempt = require_success(run)
    check_source()
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        print(f"run={run_id}", file=out)
        print(f"attempt={attempt}", file=out)


def check_ci():
    sha = check_source()
    if require_success(current_ci(sha)) != (os.environ["CI_RUN"], os.environ["CI_ATTEMPT"]):
        raise SystemExit("CI was rerun. Dispatch a new release for its new artifact.")
    return sha


def publish(tag, version, notes, files, sha, draft_only):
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
        if draft_only:
            print(f"Matching draft already exists: {tag}")
            return
        output("gh", "release", "edit", tag, "--repo", REPO, "--notes-file", notes)
        output("gh", "release", "upload", tag, "--repo", REPO, *files)
    elif draft_only:
        print(output("gh", "release", "create", tag, "--repo", REPO, "--draft",
                     "--target", sha, "--title", f"NotchPilot {version}",
                     "--notes-file", ROOT / f"docs/releases/{version}.md"))
        return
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
        check_ci() != sha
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
    query = """mutation($input: CreateCommitOnBranchInput!) {
      createCommitOnBranch(input: $input) { commit { oid } }
    }"""
    payload = {
        "query": query,
        "variables": {"input": {
            "branch": {"repositoryNameWithOwner": REPO, "branchName": "main"},
            "expectedHeadOid": sha,
            "message": {"headline": f"发布 NotchPilot {version} 签名更新清单"},
            "fileChanges": {"additions": [{
                "path": "updates/appcast.xml", "contents": base64.b64encode(feed).decode()
            }]},
        }},
    }
    # Atomic compare-and-swap. Never overwrite a newer main commit.
    result = subprocess.check_output(["gh", "api", "graphql", "--input", "-"],
                                     input=json.dumps(payload).encode())
    print("Feed commit:", json.loads(result)["data"]["createCommitOnBranch"]["commit"]["oid"])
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
    parser.add_argument("step", choices=["gate", "prepare", "sign", "deliver"])
    step = parser.parse_args().step
    if step == "gate":
        return gate()
    mode = os.environ["RELEASE_MODE"]
    if mode not in {"verify", "draft", "publish"}:
        raise SystemExit("Unknown release mode")
    key = os.environ.pop("SPARKLE_PRIVATE_KEY", "").strip().encode()
    if step != "sign":
        sha = check_ci()
    elif os.getenv("GITHUB_ACTIONS") != "true":
        raise SystemExit("Signing requires the release workflow")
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
    zh = "应用使用 ad hoc 签名，未经 Developer ID 签名和 Apple 公证。首次安装可能遇到 macOS 安全提示。"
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
    if step == "prepare":
        verify_package(info, dmg)
    elif step == "sign":
        verify_key(info, key, require_new_build=mode != "verify")
        if mode == "publish":
            summary = changes.read_text().split("## English")[0].strip().splitlines()[1:]
            sign_release(info, dmg, "\n".join(summary).strip() + "\n\n" + zh, key)
            print("Signed and verified the release DMG and appcast.")
        else:
            print("Signing key verified against the current update feed.")
    elif mode == "draft":
        publish(tag, version, notes, [], sha, draft_only=True)
    elif mode == "publish":
        feed = (OUT / "appcast.xml").read_bytes()
        publish(tag, version, notes, [dmg, checksum], sha, draft_only=False)
        publish_feed(sha, feed, version, info["SUFeedURL"])


if __name__ == "__main__":
    main()
