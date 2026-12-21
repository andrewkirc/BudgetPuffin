#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Validate the bundled history and optionally check a proposed release against Git."""
import argparse
import json
import plistlib
import re
import subprocess
from pathlib import Path

APP = Path(__file__).resolve().parents[1]
CHANGELOG = APP / "Resources/Changelog.json"
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"


def number(version):
    if not isinstance(version, str) or not re.fullmatch(VERSION, version):
        raise SystemExit(f"Expected X.Y.Z, got {version!r}")
    return tuple(map(int, version.split(".")))


def git(*args):
    return subprocess.check_output(["git", *args], cwd=APP.parent)


def config_version(ref=None):
    versions = {}
    for name in ("Info.plist", "Simulator.plist"):
        path = APP / "Config" / name
        data = git("show", f"{ref}:app/Config/{name}") if ref else path.read_bytes()
        versions[name] = plistlib.loads(data)["CFBundleShortVersionString"]
    if versions["Info.plist"] != versions["Simulator.plist"]:
        raise SystemExit(f"Mismatched CFBundleShortVersionString: {versions}")
    return versions["Info.plist"]


def validate_history(version, releases):
    number(version)
    if not isinstance(releases, list) or not releases:
        raise SystemExit("Expected a nonempty list of releases")
    previous = None
    for entry in releases:
        if not isinstance(entry, dict):
            raise SystemExit("Each release needs a version and changes")
        current = number(entry.get("version"))
        if previous is None and entry["version"] != version:
            raise SystemExit(f"First changelog entry must match app version {version}")
        if previous is not None and current >= previous:
            raise SystemExit("Changelog versions must be unique and newest first")
        changes = entry.get("changes")
        if not isinstance(changes, list) or not changes or not all(
            isinstance(line, str) and line.strip() for line in changes
        ) or len(set(changes)) != len(changes):
            raise SystemExit(f"Expected distinct nonempty release notes for {entry['version']}")
        previous = current


def check_release(base=None):
    version = config_version()
    validate_history(version, json.loads(CHANGELOG.read_text(encoding="utf-8")))
    if base:
        baseline = number(config_version(base))
        for tag in git("tag", "--list", "v*").decode().splitlines():
            if re.fullmatch("v" + VERSION, tag):
                baseline = max(baseline, number(tag[1:]))
        if number(version) <= baseline:
            raise SystemExit(f"{version} must be newer than {base} and existing version tags")
    return version


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", help="Require a new version above this ref and all version tags")
    print(check_release(parser.parse_args().base))
