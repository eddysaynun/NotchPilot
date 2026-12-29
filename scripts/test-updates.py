#!/usr/bin/env python3
"""Run a disposable Sparkle client against a signed, loopback-only package feed."""

import http.server
import platform
import plistlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from pathlib import Path

from sign_update import ROOT, TOOLS, sign_feed


class FeedServer(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.requests.append(self.path)
        if self.path == "/appcast.xml":
            data = self.server.feed
        elif self.path == "/NotchPilot.dmg":
            data = self.server.package
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


def test(work, server):
    url = f"http://127.0.0.1:{server.server_port}"
    base = plistlib.loads((ROOT / "Info.plist").read_bytes())
    version = base["CFBundleShortVersionString"]
    suffix = "" if "--release" in sys.argv else "-local"
    package = ROOT / "dist" / f"NotchPilot-{version}-{platform.machine()}{suffix}.dmg"
    server.package = package.read_bytes()
    subprocess.run(["ditto", "-x", "-k", ROOT / "dist/NotchPilot.zip",
                    work / "expanded"], check=True)
    contents = work / "Test.app/Contents"
    contents.mkdir(parents=True)
    original = work / "expanded/NotchPilot.app/Contents"
    assert plistlib.loads((original / "Info.plist").read_bytes()) == base
    for source in (ROOT / "Sources/NotchPilot/Sounds").glob("*.wav"):
        assert (original / "Resources/Sounds" / source.name).read_bytes() == source.read_bytes()
    subprocess.run(
        ["ditto", original / "Frameworks", contents / "Frameworks"], check=True
    )
    executable = contents / "MacOS/NotchPilot"
    executable.parent.mkdir()
    subprocess.run(
        [
            "swiftc",
            "-swift-version",
            "6",
            "-F",
            contents / "Frameworks",
            "-Xlinker",
            "-rpath",
            "-Xlinker",
            "@executable_path/../Frameworks",
            ROOT / "Sources/NotchPilot/UpdateController.swift",
            ROOT / "Tests/Sparkle/main.swift",
            "-o",
            executable,
        ],
        check=True,
    )
    # Never sign test updates with the distribution key.
    key = work / "seed"
    pubkey = subprocess.check_output([executable, "--key", key], text=True).strip()
    key_args = ["-f", key]
    feed = work / "appcast.xml"
    identifier = "com.heyedwardchen.NotchPilot.test." + uuid.uuid4().hex
    info = dict(
        base,
        CFBundleIdentifier=identifier,
        SUFeedURL=url + "/appcast.xml",
        SUPublicEDKey=pubkey,
        NSAppTransportSecurity={"NSAllowsLocalNetworking": True},
    )
    sig = sign_feed(
        info, package, url + "/NotchPilot.dmg", feed, ["-f", "-"], "Local smoke test",
        key=key.read_bytes(),
    )
    subprocess.run(["swift", ROOT / "scripts/verify-archive.swift", pubkey, sig, package], check=True)
    signed = feed.read_bytes()
    cache = Path.home() / "Library/Caches" / identifier
    build = int(info["CFBundleVersion"])

    def run(label, expected, *flags, current=build - 1, status=0, download=False):
        server.requests = []
        client = dict(info, CFBundleVersion=str(current))
        (contents / "Info.plist").write_bytes(plistlib.dumps(client))
        subprocess.run(
            ["codesign", "--force", "--sign", "-", contents.parent],
            check=True,
            stderr=subprocess.PIPE,
        )
        result = subprocess.run(
            [executable, *flags],
            check=False,
            capture_output=True,
            text=True,
            timeout=30,
        )
        print(label, result.stdout.strip(), server.requests, flush=True)
        assert result.returncode == status and expected in result.stdout, result.stderr
        if "--idle" in flags or "--toggle" in flags:
            assert not server.requests
            return
        assert "/appcast.xml" in server.requests
        assert ("/NotchPilot.dmg" in server.requests) == download

    try:
        server.feed = signed
        run("default", "automatic checks off", "--idle")
        # Verify that an empty signed channel works before the first public release.
        feed.write_bytes(
            signed[: signed.index(b"<item>")] + signed[signed.index(b"</channel>") :]
        )
        subprocess.run([TOOLS / "sign_update", *key_args, feed], check=True)
        server.feed = feed.read_bytes()
        run("empty feed", "no update")
        server.feed = signed
        run("current", "no update", current=build)
        run("downgrade", "no update", current=build + 1)
        run("pending approval", "NotchPilot.Update 2", "--active", status=1)
        for label, before, after, expected in [
            ("wrong product", identifier.encode(), b"org.example.unrelated", "1000"),
            (
                "package refused",
                b'installationType="application"',
                b'installationType="package"',
                "1000",
            ),
        ]:
            feed.write_bytes(signed.replace(before, after))
            subprocess.run([TOOLS / "sign_update", *key_args, feed], check=True)
            server.feed = feed.read_bytes()
            run(label, expected, status=1)
        server.feed = signed.replace(b"Local smoke test", b"FAKED smoke test")
        run("tampered feed", "1000", status=1)
        server.feed = signed
        run("switch", "updates toggled", "--toggle")
        run("manual", "download complete", download=True)
        (downloaded,) = cache.rglob("*.dmg")
        assert downloaded.read_bytes() == server.package
        verify = [TOOLS / "sign_update", *key_args, "--verify", downloaded, sig]
        subprocess.run(verify, check=True)
        with downloaded.open("ab") as bad:
            bad.write(b"tamper")
        assert subprocess.run(verify, check=False, capture_output=True).returncode != 0
        # Previous manual checks set the last-check date. Start a fresh scheduler cycle.
        subprocess.run(
            ["defaults", "delete", identifier], check=False, stderr=subprocess.DEVNULL
        )
        # Install only a new build of the disposable client, with its random ID and key.
        image = work / "image"
        updated = image / "Test.app"
        subprocess.run(["ditto", contents.parent, updated], check=True)
        (updated / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        subprocess.run(["codesign", "--force", "--sign", "-", updated], check=True)
        mock = work / "mock.dmg"
        subprocess.run(["hdiutil", "create", "-quiet", "-srcfolder", image,
                        "-fs", "HFS+", "-format", "UDZO", mock], check=True)
        sign_feed(info, mock, url + "/NotchPilot.dmg", feed, key_args, "Automatic test")
        server.feed = feed.read_bytes()
        server.package = mock.read_bytes()
        run("automatic", "install on quit", "--auto", download=True)
        for _ in range(100):
            installed = contents / "Info.plist"
            if installed.exists() and plistlib.loads(installed.read_bytes()) == info:
                break
            time.sleep(0.1)
        else:
            raise AssertionError("Temporary app did not update on quit")
        print("Automatic installation verified on the disposable client.")
    finally:
        shutil.rmtree(cache, ignore_errors=True)
        subprocess.run(
            ["defaults", "delete", identifier], check=False, stderr=subprocess.DEVNULL
        )


if __name__ == "__main__":
    with (
        tempfile.TemporaryDirectory() as directory,
        http.server.HTTPServer(("127.0.0.1", 0), FeedServer) as server,
    ):
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            test(Path(directory), server)
        finally:
            server.shutdown()
