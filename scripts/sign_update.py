#!/usr/bin/env python3
"""Verify release artifacts and sign Sparkle feeds without publishing them."""

import os
import plistlib
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / ".build/artifacts/sparkle/Sparkle/bin"
NAMESPACE = "http://www.andymatuschak.org/xml-namespaces/sparkle"


def sign_feed(info, package, url, output, key_args, notes, *, key=None):
    signer = [TOOLS / "sign_update", *key_args]
    signature = subprocess.check_output([*signer, "-p", package], input=key).decode().strip()
    subprocess.run([*signer, "--verify", package, signature], input=key, check=True)
    rss = ET.Element("rss", version="2.0", attrib={"xmlns:sparkle": NAMESPACE})
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "NotchPilot"
    ET.SubElement(channel, "sparkle:bundleIdentifier").text = info["CFBundleIdentifier"]
    item = ET.SubElement(channel, "item")
    version = info["CFBundleShortVersionString"]
    ET.SubElement(item, "title").text = f"NotchPilot {version}"
    ET.SubElement(item, "sparkle:version").text = info["CFBundleVersion"]
    ET.SubElement(item, "sparkle:shortVersionString").text = version
    ET.SubElement(item, "sparkle:minimumSystemVersion").text = info[
        "LSMinimumSystemVersion"
    ]
    ET.SubElement(item, "description", {"sparkle:format": "plain-text"}).text = notes
    ET.SubElement(
        item,
        "enclosure",
        {
            "url": url,
            "length": str(package.stat().st_size),
            "type": "application/octet-stream",
            "sparkle:installationType": "application",
            "sparkle:edSignature": signature,
        },
    )
    ET.ElementTree(rss).write(output, encoding="utf-8", xml_declaration=True)
    subprocess.run([*signer, output], input=key, check=True)
    subprocess.run([*signer, "--verify", output], input=key, check=True)
    return signature


def verify_package(info, package):
    version = info["CFBundleShortVersionString"]
    if package.name != f"NotchPilot-{version}-arm64.dmg":
        raise SystemExit("Unexpected release filename")
    subprocess.run(["hdiutil", "verify", "-quiet", package], check=True)
    with tempfile.TemporaryDirectory() as directory:
        volume = Path(directory) / "volume"
        volume.mkdir()
        subprocess.run(["hdiutil", "attach", "-readonly", "-nobrowse",
                        "-mountpoint", volume, package], check=True)
        try:
            app = volume / "NotchPilot.app"
            if plistlib.loads((app / "Contents/Info.plist").read_bytes()) != info:
                raise SystemExit("Packaged metadata differs from Info.plist")
            subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
            subprocess.run(["lipo", app / "Contents/MacOS/NotchPilot", "-verify_arch", "arm64"], check=True)
        finally:
            subprocess.run(["hdiutil", "detach", volume], check=True)


def verify_key(info, key, require_new_build):
    if not key:
        raise SystemExit("Missing SPARKLE_PRIVATE_KEY in release environment.")
    # A random challenge exercises the signing path even for an already released version.
    with tempfile.TemporaryDirectory() as directory:
        challenge = Path(directory) / "challenge.bin"
        challenge.write_bytes(os.urandom(32))
        signature = subprocess.check_output(
            [TOOLS / "sign_update", "-f", "-", "-p", challenge], input=key
        ).decode().strip()
        subprocess.run(["swift", ROOT / "scripts/verify-archive.swift",
                        info["SUPublicEDKey"], signature, challenge], check=True)
    previous = ROOT / "updates/appcast.xml"
    # Check continuity with the actual signed channel without importing a keychain item.
    subprocess.run([TOOLS / "sign_update", "-f", "-", "--verify", previous],
                   input=key, check=True)
    channel = ET.parse(previous).find("channel")
    if channel.findtext(f"{{{NAMESPACE}}}bundleIdentifier") != info["CFBundleIdentifier"]:
        raise SystemExit("Unexpected feed bundle identifier")
    builds = channel.findall(f"item/{{{NAMESPACE}}}version")
    if require_new_build and any(int(old.text) >= int(info["CFBundleVersion"]) for old in builds):
        raise SystemExit("Build must be newer than every build in the live feed.")


def sign_release(info, package, notes, key):
    version = info["CFBundleShortVersionString"]
    url = f"https://github.com/eddysaynun/NotchPilot/releases/download/v{version}/{package.name}"
    output = ROOT / "dist/appcast.xml"
    signature = sign_feed(info, package, url, output, ["-f", "-"], notes, key=key)
    # Verify the archive with the public key in the app, independently of the signer.
    subprocess.run(["swift", ROOT / "scripts/verify-archive.swift", info["SUPublicEDKey"],
                    signature, package], check=True)
