# BudgetPuffin builds and releases

The [BudgetPuffin workflow](../.github/workflows/budgetpuffin.yml) runs on GitHub-hosted [Apple Silicon runners](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md). Pull requests and pushes to `main` trigger app builds when they change Swift sources, property lists, artwork, the sample receipt, the bundled license, app tests or build and packaging scripts. Website-only changes use the separate [Website workflow](../.github/workflows/website.yml). A change to both runs both workflows.

To build any revision on demand, select **Actions → BudgetPuffin → Run workflow** and choose a branch. Manual and automatic test builds run `sh app/Tests/run.sh`, check the signing rules with synthetic profiles, compile the Mac and iOS CloudKit code, and upload **BudgetPuffin-test-packages**. These builds need no Apple account. Download and unpack the artifact to get the individual archives. Version tags still run the release process regardless of the files changed.

## Install a build

Personal budgets use the current preview’s storage format. Earlier development saves and backups are unsupported. Use the [encrypted backup instructions](guides/backup.md) to move between devices on the same version.

| Download | How to use it |
| --- | --- |
| `BudgetPuffin-Mac-arm64-notarized.zip` | Unzip, move the app to Applications and open it on an Apple Silicon Mac running macOS 15 or later. |
| `BudgetPuffin-Mac-arm64-adhoc.zip` | Local testing on Apple Silicon. Gatekeeper may block this unnotarized download. Build from reviewed source with `./app/scripts/build.sh mac` and `./app/scripts/launch.sh mac` if necessary. |
| `BudgetPuffin-Simulator-arm64.zip` | Unzip and drag the app onto a booted iPhone or iPad simulator on an Apple Silicon Mac. Use iOS or iPadOS 18 or later. |
| `BudgetPuffin-iPhone-iPad-AdHoc.ipa` | Install with Apple Configurator on a registered iPhone or iPad running version 18 or later. Follow Apple's [Developer Mode guidance](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) if prompted. The profile limits installations to the selected devices and expires. |
| `BudgetPuffin-iPhone-iPad-unsigned.zip` | Device SDK compilation check only. This app lacks an Apple distribution signature and cannot be installed on a device. |

Only the notarized Mac app and the distribution-signed IPA include production CloudKit sharing. The signed Mac app uses App Sandbox and has its own Application Support directory. A budget saved by a local unsandboxed build may be absent in that app. Keep backups before changing builds.

For a local package check, use Xcode and Python 3 on Apple Silicon. The following commands write to a new output directory each time and leave the normal development builds alone.

```sh
mkdir -p .build
export BUDGETPUFFIN_BUILD_DIR="$(mktemp -d "$PWD/.build/budgetpuffin-check.XXXXXXXX")"
python3 app/scripts/test_signing.py
python3 app/scripts/package.py
ls "$BUDGETPUFFIN_BUILD_DIR/packages"
```

The packager compiles the Swift sources under `app/Sources/` with optimization, verifies code signatures, checks each executable's platform and validates the phone and tablet device families. `./app/scripts/build.sh device` also works independently. Use `BUDGETPUFFIN_CLOUD=1 ./app/scripts/build.sh mac` or `BUDGETPUFFIN_CLOUD=1 ./app/scripts/build.sh device` for compile checks only. Those builds lack the entitlements needed to use iCloud.

The iPhone Duo layout compiles only with Xcode 27.1 or later. A build from an older Xcode leaves it out and uses the usual phone and tablet layouts. Check the `xcodebuild -version` line in the workflow log before saying a release supports it.

## Release a version

For “open PR” requests, use the [BudgetPuffin PR skill](../.agents/skills/budgetpuffin-open-pr/SKILL.md). Include the release metadata in the same PR as the app change. Leave versions and history alone for docs, site or tooling changes that don't affect what people install.

1. Fetch main and tags with `git fetch origin main --tags`. Choose a new patch version for a fix or a minor version for a feature. Reuse the branch's proposed version on subsequent runs if it's still available.
2. Set `CFBundleShortVersionString` in [Info.plist](../app/Config/Info.plist) and [Simulator.plist](../app/Config/Simulator.plist). Add one matching entry at the top of [Changelog.json](../app/Resources/Changelog.json). This file supplies **Settings → Changelog** on all platforms.
3. Run `python3 app/scripts/check_release.py --base origin/main` to verify the proposed version exceeds main and existing version tags. Run `make test-app` and the local package check above. Packaging verifies the bundled changelog against the source.

After checks pass on a qualifying push to `main`, the workflow builds and publishes the GitHub Release if neither the matching `vMAJOR.MINOR.PATCH` tag nor the release exists. Opening a PR only builds test packages.

Pushing a `vMAJOR.MINOR.PATCH` tag directly still works as before and starts distribution after checks pass. Only `vMAJOR.MINOR.PATCH` with numeric components is accepted. The tag or plist version supplies the app version and the workflow run number supplies the build number. The publish job checks SHA-256 sums and creates a GitHub Release with generated notes and the archives. It cannot overwrite an existing release. Download all assets together to run `shasum -a 256 -c SHA256SUMS`.

Each platform can be configured independently. With no secrets, the release contains the same kinds of archives as a test run. A partially configured platform, expired profile, mismatched identity or failed notarization stops publication. A manual run never publishes or uses Apple credentials.

## Configure signed releases

1. Protect the repository's `main` branch and `v*` tags. Create a GitHub Actions environment called `apple-release`, limit deployment to `main` and trusted version tags and restrict who can authorize the environment. Store signing values there as [environment secrets](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications). Tagged code runs with these credentials, so review the entire tagged revision. Only the final publish job has repository write permission.
2. In Apple Developer, register explicit app IDs for `local.budgetpuffin.mac` and `local.budgetpuffin.mobile`. [Enable CloudKit](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app) on both and assign the same container, `iCloud.local.budgetpuffin`. In the CloudKit console create record type `MemberStatement` with a Bytes field named `statement`. No custom indexes are needed. [Deploy the schema to production](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema) before distribution.
3. Generate fresh [profiles](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) for these identifiers and their matching distribution certificates. Export each certificate and private key together as a password-protected PKCS#12 file. Encode the files as single-line base64, for example `base64 -i profile.mobileprovision | pbcopy` on Mac. Keep the files, passwords and encoded values out of Git, issue reports and logs.

| Platform | Environment secrets | Contents |
| --- | --- | --- |
| Mac | `MAC_P12_BASE64`, `MAC_P12_PASSWORD` | Developer ID Application identity and its export password |
| Mac | `MAC_PROFILE_BASE64` | Developer ID provisioning profile with CloudKit for the Mac app |
| Mac | `MAC_APPLE_ID`, `MAC_APP_PASSWORD` | Apple Account email and app-specific password for [notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) |
| iPhone and iPad | `IOS_P12_BASE64`, `IOS_P12_PASSWORD` | Apple Distribution identity and its export password |
| iPhone and iPad | `IOS_PROFILE_BASE64` | [Ad Hoc distribution profile](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile) for the mobile app and all intended devices |

**Device privacy.** The IPA includes its profile and registered device IDs. Configure ad hoc iOS signing only in a private repository with trusted readers. The public workflow refuses to package an ad hoc IPA. Leave the iOS signing values unset to produce an unsigned device build.

**Source availability.** Each bundle contains the [MPL 2.0 license](../LICENSE) and a link to the source in Settings. Release notes point to the exact commit. If you redistribute modified builds, provide the matching covered source to recipients and update the source location. See [licensing](../LICENSING.md).

The signing script uses a temporary keychain, selects a valid certificate listed in the profile and generates minimal production entitlements. The Mac app permits outbound networking and user-selected file access. The job enables hardened runtime, submits the Mac archive for notarization and verifies the stapled ticket before packaging. The iPhone and iPad build is one universal IPA for registered devices. This workflow does not submit to TestFlight or the App Store.
