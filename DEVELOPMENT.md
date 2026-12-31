# Building Cue

Use Swift 6.3 or later on a Mac running macOS 15 or later. The Swift 6.3 floor comes from `FloatingPermissions` (`swift-tools-version: 6.3`), not from Cue's own code. `Package.swift` declares the same floor.

Building the app needs only the Command Line Tools (SwiftPM, the macOS SDK, and `ditto`/`codesign`/`otool`/`plutil`). Running the tests reliably needs full Xcode 26 or later, or a standalone Swift 6.3+ toolchain — CLT-only installs can fail intermittently on Swift Testing macro loading (swiftlang/swift-build#1870). The build scripts check these prerequisites with `Scripts/preflight.sh` and print what they find before compiling.

Building and testing are separate: `swift test` is verification, not a prerequisite for building. To build the app:

```sh
git clone https://github.com/nijaru/cue.git
cd cue
sh Scripts/build-app.sh
open .build/Cue.app
```

`Scripts/build-app.sh` signs with `CUE_SIGN_IDENTITY` if set, otherwise a local `Cue Local Development` certificate if available, falling back to ad hoc signing (which can reset macOS permissions between builds — the script warns when this happens). Set `CUE_BUILD_CONFIG=release` for a release bundle. It resolves dependencies first, so a network or checksum failure is reported before compilation.

To run the CLI from a checkout, use `swift run -c release cue --help`. For a standalone installation, keep the bundled CLI inside `Cue.app` so it can find its frameworks. Add `/Applications/Cue.app/Contents/Helpers` to your `PATH`.

For a local release-mode build with the bundled CLI and no update feed, run:

```sh
mkdir -p .build
stage=$(mktemp -d .build/local.XXXXXX)
CUE_PACKAGE_DIR="$stage" CUE_BUILD_CONFIG=release sh Scripts/build-app.sh
```

Quit Cue before replacing an installed copy with `$stage/Cue.app`. Keep the same signing identity to preserve permissions. Never distribute a development-signed build.

## Prebuilt snapshot

Run `sh Scripts/package.sh --prebuilt` on Apple Silicon. It creates `.build/dist/Cue-prebuilt-macos-arm64.zip` and its `.sha256` file, verifies the extracted app, and tests the bundled CLI. The snapshot is ad hoc signed and has no Sparkle feed. It doesn’t require a version change or the update signing key.

## Release builds

For an approved version change, fetch release tags with `git fetch --tags`, then preview `python3 Scripts/version.py --next X.Y.Z`. Add `--write` to update the marketing version and increment the Sparkle build number together. Both must exceed all locally tagged releases. Review and commit the plist before packaging. Version 0.0.1 and build 1 are retired; local test packaging still works without a version change.

Run `sh Scripts/package.sh` on Apple Silicon to build the app and bundled CLI in `.build/dist/`. The script verifies the extracted app and runs the CLI through a symlink. It uses ad hoc signing, not Developer ID signing or notarization. It leaves `.build/Cue.app` untouched.

To verify a clean, committed checkout builds and packages end to end (including `package.sh`), run `sh Scripts/verify-clean-build.sh`. It clones HEAD into a temp directory and aborts on a dirty working tree.

Before pushing, run the same checks as a pull request locally with [Arbitre](https://github.com/jdx/arbitre):

```sh
arbitre run release -e pull_request --in-place --sandbox=off
```

Only run this on trusted code. SwiftPM needs to create its own sandbox.

The **Build macOS release** workflow runs tests on pull requests and manual dispatch, not on pushes to main. Manual dispatch also packages the app after tests pass and uploads the ZIP and checksum as workflow artifacts. It does not publish a release. To include packaging locally, replace `pull_request` with `workflow_dispatch`.

### Signing updates

Source builds and prebuilt snapshots show **View Releases…** in the menu bar and General settings. Versioned release builds use Sparkle and show **Check for Updates…** instead. They check daily by default. General settings also offers hourly, weekly and manual checks. A dot on the idle menu bar icon and **View Update…** indicate a pending update. Automatic installation is opt-in. Direct downloads and Homebrew use the same ZIP; the cask should declare `auto_updates true`.

After packaging and before tagging, run `sh Scripts/sign-updates.sh` on the signing Mac. It uses the `com.nijaru.Cue` Sparkle key in Keychain to generate `.build/dist/appcast.xml` and verify both signatures. Keep a secure backup of the signing key. Never commit it or send it to CI.

The signed feed must identify `com.nijaru.Cue`. The feed points to the versioned ZIP on GitHub. An approved release must attach the unchanged `appcast.xml` and matching ZIP to the same `v<version>` release. Rebuilding requires signing again. The scripts do not publish anything. Sparkle signatures are separate from Developer ID signing and notarization.

Release checklist (no step is automated):

1. Fetch tags, preview `python3 Scripts/version.py --next X.Y.Z`, then `--write` it with approval and commit the plist.
2. Run `sh Scripts/package.sh` and confirm `.build/dist/` contains the ZIP and its `.sha256`.
3. Run `sh Scripts/sign-updates.sh` on the signing Mac and confirm `.build/dist/appcast.xml` is generated.
4. Create the `v<version>` GitHub release and attach the ZIP, its `.sha256`, and the unchanged `appcast.xml`.

## Tests

Run tests when verifying behavior, not before every build:

```sh
sh Scripts/preflight.sh test
swift test
```

A default `swift test` skips the model-gated integration tests below, so a green run does not prove recognition quality. On a CLT-only install, a clean `swift test` can fail intermittently on Swift Testing macro loading; retry once, or install full Xcode or a standalone Swift toolchain.

Optional offline integration tests use installed models and synthetic speech. Enable only the models you've installed:

```sh
CUE_TEST_NANO=1 swift test
CUE_TEST_FULL=1 swift test --filter fullPreservesInstructionsAcrossPauses
CUE_TEST_ULTRA=1 swift test --filter failedUltraSwitch  # requires Nano too
```

To run the full suite, install all three speech models and Emberon-2 first:

```sh
CUE_TEST_NANO=1 CUE_TEST_FULL=1 CUE_TEST_ULTRA=1 CUE_TEST_CLEANUP=1 CUE_TEST_FRENCH=1 swift test
```

Shortcut tests feed decoded events directly to the monitor. They don't verify macOS event suppression. For a manual check, use a disposable text document: start dictating, press Return, and confirm that the transcript appears without a newline. Start another take and press Escape. The document should stay unchanged.

## Troubleshooting

| Failure | Likely cause |
| --- | --- |
| `preflight: Swift … found; Cue requires Swift 6.3` | CLT ships the Swift version for that macOS major. Install Xcode 26+ or a standalone Swift 6.3+ toolchain. |
| `TestingMacros … plugin not found` / `no such module 'Testing'` | CLT-only Swift Testing issue. Retry once, or use full Xcode / standalone Swift. Building the app is unaffected. |
| `checksum mismatch` / network error during `resolve dependencies` | Binary target download failed. Check the network, then re-run `sh Scripts/build-app.sh`. |
| `expected exactly one … under .build/artifacts` | SwiftPM artifact layout differs from a clean build. Delete `.build` and re-run; report the output if it persists. |
| `PackageFrameworks rpath remains` | Packaging failed to strip SwiftPM's local rpath. Delete `.build` and re-run; report the output. |
| Ad-hoc signing warning, then permission prompts reset | No `Cue Local Development` identity. Set `CUE_SIGN_IDENTITY` to a stable identity for local development. |
