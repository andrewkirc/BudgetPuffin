#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Build fresh, versioned BudgetPuffin archives using only Xcode and the standard library."""
import argparse
import os
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path

from signing import configuration, sign

APP_DIR = Path(__file__).resolve().parents[1]
ROOT = Path(__file__).resolve().parents[2]
BUILD = Path(os.environ.get("BUDGETPUFFIN_BUILD_DIR", ROOT / ".build/distribution")).resolve()


def config_version():
    versions = {}
    for name in ("Info.plist", "Simulator.plist"):
        with (APP_DIR / "Config" / name).open("rb") as file:
            versions[name] = plistlib.load(file)["CFBundleShortVersionString"]
    if versions["Info.plist"] != versions["Simulator.plist"]:
        raise SystemExit(
            f"Mismatched CFBundleShortVersionString: "
            f"Info.plist={versions['Info.plist']} vs Simulator.plist={versions['Simulator.plist']}"
        )
    return versions["Info.plist"]


def build(target, signed, expected_version=None):
    env = dict(os.environ, BUDGETPUFFIN_BUILD_DIR=str(BUILD), BUDGETPUFFIN_CLOUD=str(int(signed)),
               BUDGETPUFFIN_RELEASE="1", REVIEW="0")
    result = subprocess.check_output([APP_DIR / "scripts" / "build.sh", target], env=env, text=True)
    app = Path(result.strip())
    mac = target == "mac"
    contents = app / "Contents" if mac else app
    with (contents / "Info.plist").open("rb") as file:
        info = plistlib.load(file)
    if expected_version and info.get("CFBundleShortVersionString") != expected_version:
        raise SystemExit(
            f"Unexpected CFBundleShortVersionString for {target}: "
            f"{info.get('CFBundleShortVersionString')} != {expected_version}"
        )
    resources = contents / "Resources" if mac else contents
    if (resources / "LICENSE.txt").read_bytes() != (ROOT / "LICENSE").read_bytes():
        raise SystemExit(f"Wrong license in {target} package")
    if "GITHUB_SHA" in os.environ:
        source = f"https://github.com/{os.environ['GITHUB_REPOSITORY']}/tree/{os.environ['GITHUB_SHA']}"
        if info.get("BudgetPuffinSource") != source:
            raise SystemExit(f"Source link does not match the packaged revision for {target}")
    executable = (contents / "MacOS" if mac else app) / info["CFBundleExecutable"]
    platform = {"mac": "MACOS", "sim": "IOSSIMULATOR", "device": "IOS"}[target]
    binary = subprocess.check_output(["xcrun", "vtool", "-show-build", executable], text=True)
    if not re.search(rf"platform\s+{platform}\b", binary):
        raise SystemExit(f"Wrong Mach-O platform for {target}")
    if not mac:
        expected = "iPhoneOS" if target == "device" else "iPhoneSimulator"
        if info["CFBundleSupportedPlatforms"] != [expected] or info["UIDeviceFamily"] != [1, 2]:
            raise SystemExit(f"Invalid iPhone/iPad platform metadata for {target}")
    if target == "sim":
        sections = subprocess.check_output(["xcrun", "otool", "-l", executable], text=True)
        if not all(f"sectname {key}" in sections for key in ("__entitlements", "__ents_der")):
            raise SystemExit("Missing simulator Keychain entitlements")
    if bool(info.get("CKSharingSupported")) != signed:
        raise SystemExit(f"Unexpected CloudKit configuration for {target}")
    return app


def archive(source, destination):
    subprocess.run(["ditto", "-c", "-k", "--keepParent", "--sequesterRsrc",
                    source, destination], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="Enable configured distribution signing for vMAJOR.MINOR.PATCH")
    args = parser.parse_args()
    version = config_version()
    credentials = {}
    expected_version = version
    if args.tag:
        if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", args.tag):
            parser.error("Expected a version tag like v1.2.3")
        os.environ["BUDGETPUFFIN_VERSION"] = args.tag[1:]
        credentials = configuration()
        expected_version = None
    if "GITHUB_RUN_NUMBER" in os.environ:
        os.environ["BUDGETPUFFIN_BUILD_NUMBER"] = os.environ["GITHUB_RUN_NUMBER"]

    # Refuse to mix a previous release's files into a new upload.
    output = BUILD / "packages"
    output.mkdir(parents=True, exist_ok=True)
    if any(output.iterdir()):
        raise SystemExit(f"Choose a fresh BUDGETPUFFIN_BUILD_DIR to avoid mixing files from {output}")
    for target, label in (("mac", "Mac-arm64-adhoc"), ("sim", "Simulator-arm64"),
                          ("device", "iPhone-iPad-unsigned")):
        signed = target in credentials
        print(f"Building {target}, distribution signing = {signed}", flush=True)
        app = build(target, signed, expected_version)
        if signed:
            with tempfile.TemporaryDirectory() as folder:
                work = Path(folder)
                sign(target, app, credentials[target], work)
                if target == "device":
                    payload = work / "Payload"
                    payload.mkdir()
                    subprocess.run(["ditto", app, payload / app.name], check=True)
                    subprocess.run(["ditto", "-c", "-k", "--keepParent", "--norsrc",
                                    payload, output / "BudgetPuffin-iPhone-iPad-AdHoc.ipa"], check=True)
                    continue
                label = "Mac-arm64-notarized"
        archive(app, output / f"BudgetPuffin-{label}.zip")
    print(output)


if __name__ == "__main__":
    main()
