# SPDX-License-Identifier: MPL-2.0
"""Distribution signing on a disposable macOS runner. Never pass secrets to the compiler."""
import base64
import datetime
import hashlib
import os
import plistlib
import secrets
import subprocess

CONTAINER = "iCloud.local.budgetpuffin"
ICLOUD = "com.apple.developer.icloud-"
TEAM = "com.apple.developer.team-identifier"


def configuration():
    # Empty sets deliberately produce test packages. Partial sets must never downgrade.
    profiles = {}
    for target, prefix in (("device", "IOS"), ("mac", "MAC")):
        keys = ["P12_BASE64", "P12_PASSWORD", "PROFILE_BASE64"]
        if target == "mac":
            keys += ["APPLE_ID", "APP_PASSWORD"]
        values = {key: os.environ.pop(f"{prefix}_{key}", "") for key in keys}
        if not any(values.values()):
            continue
        if not all(values.values()):
            raise SystemExit(f"Incomplete {prefix} signing secrets. See docs/distribution.md.")
        if target == "device" and os.environ.get("ALLOW_IPA") != "true":
            raise SystemExit("Ad Hoc profiles expose registered device IDs. See docs/distribution.md.")
        profiles[target] = values
    return profiles


def entitlements(profile, bundle_id, mac):
    if profile["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        raise SystemExit("Expired provisioning profile")
    grants = profile["Entitlements"]
    app_key = "com.apple.application-identifier" if mac else "application-identifier"
    app_id = profile["ApplicationIdentifierPrefix"][0] + "." + bundle_id
    team = profile["TeamIdentifier"][0]
    if grants.get(app_key) != app_id or grants.get(TEAM) != team:
        raise SystemExit("Provisioning profile does not match the app ID or team")
    if mac:
        if not profile.get("ProvisionsAllDevices"):
            raise SystemExit("Expected Developer ID profile")
    elif not profile.get("ProvisionedDevices") or grants.get("get-task-allow"):
        raise SystemExit("Expected Ad Hoc distribution profile for registered devices")
    if (CONTAINER not in grants.get(ICLOUD + "container-identifiers", [])
            or "CloudKit" not in grants.get(ICLOUD + "services", [])):
        raise SystemExit("Missing CloudKit service or BudgetPuffin container in profile")

    result = {
        app_key: app_id,
        TEAM: team,
        ICLOUD + "container-identifiers": [CONTAINER],
        ICLOUD + "services": ["CloudKit"],
        ICLOUD + "container-environment": "Production",
    }
    if mac:
        result.update({
            "com.apple.security.app-sandbox": True,
            "com.apple.security.network.client": True,
            "com.apple.security.files.user-selected.read-write": True,
        })
    return result


def run(*args):
    # CalledProcessError includes the entire argument vector, potentially including secrets.
    result = subprocess.run(args, stdout=subprocess.PIPE)
    if result.returncode:
        raise SystemExit(f"{args[0]} {args[1]} failed ({result.returncode})")
    return result.stdout


def sign(target, app, values, work):
    mac = target == "mac"
    contents = app / "Contents" if mac else app
    embedded = contents / ("embedded.provisionprofile" if mac else "embedded.mobileprovision")
    embedded.write_bytes(base64.b64decode(values["PROFILE_BASE64"]))
    profile = plistlib.loads(run("security", "cms", "-D", "-i", embedded))
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    claims = entitlements(profile, info["CFBundleIdentifier"], mac)
    path = work / "app.entitlements"
    path.write_bytes(plistlib.dumps(claims))
    keychain = work / "budgetpuffin.keychain-db"
    password = secrets.token_hex(32)
    p12 = work / "distribution.p12"
    p12.write_bytes(base64.b64decode(values["P12_BASE64"]))

    run("security", "create-keychain", "-p", password, keychain)
    try:
        run("security", "unlock-keychain", "-p", password, keychain)
        run("security", "import", p12, "-k", keychain, "-x", "-P", values["P12_PASSWORD"],
            "-T", "/usr/bin/codesign")
        run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:",
            "-s", "-k", password, keychain)
        identities = run("security", "find-identity", "-v", "-p", "codesigning", keychain).decode()
        kind = "Developer ID Application:" if mac else "Apple Distribution:"
        # security and codesign identify certificates by SHA-1 fingerprint.
        allowed = [hashlib.sha1(cert).hexdigest().upper() for cert in profile["DeveloperCertificates"]]
        identity = next((fingerprint for fingerprint in allowed for line in identities.splitlines()
                         if fingerprint in line and kind in line), None)
        if not identity:
            raise SystemExit(f"No valid {kind} identity matching the provisioning profile")
        options = ["--options", "runtime", "--timestamp"] if mac else []
        run("codesign", "--force", "--sign", identity, "--keychain", keychain, *options,
            "--generate-entitlement-der", "--entitlements", path, app)
        run("codesign", "--verify", "--strict", app)
    finally:
        run("security", "delete-keychain", keychain)

    if mac:
        archive = work / "submission.zip"
        run("ditto", "-c", "-k", "--keepParent", "--sequesterRsrc", app, archive)
        response = run("xcrun", "notarytool", "submit", archive, "--apple-id", values["APPLE_ID"],
                       "--password", values["APP_PASSWORD"], "--team-id", claims[TEAM],
                       "--wait", "--no-progress", "--output-format", "plist")
        submission = plistlib.loads(response)
        if submission["status"] != "Accepted":
            raise SystemExit(f"Notarization failed. Inspect submission {submission['id']}.")
        run("xcrun", "stapler", "staple", app)
        run("xcrun", "stapler", "validate", app)
        run("spctl", "--assess", "--type", "execute", app)
