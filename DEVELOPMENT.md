# Building Cue

Use Swift 6.3 or later on an Apple Silicon Mac running macOS 15 or later. SwiftPM resolves the pinned dependencies on the first build. FloatingPermissions handles the Accessibility guide in the app. Swift Argument Parser is linked only into the CLI.

```sh
git clone https://github.com/nijaru/cue.git
cd cue
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

`Scripts/build-app.sh` signs with `CUE_SIGN_IDENTITY` if set, otherwise a local `Cue Local Development` certificate if available, falling back to ad hoc signing (which can reset macOS permissions between builds). Set `CUE_BUILD_CONFIG=release` for a release bundle.

For the CLI alone, run `swift build -c release --product cue` and install the resulting `cue` executable in a directory on your `PATH`.

For a local release-mode build with the bundled CLI and no update feed, run:

```sh
mkdir -p .build
stage=$(mktemp -d .build/local.XXXXXX)
CUE_PACKAGE_DIR="$stage" CUE_BUILD_CONFIG=release sh Scripts/build-app.sh
```

Quit Cue before replacing an installed copy with `$stage/Cue.app`. Keep the same signing identity to preserve permissions. Never distribute a development-signed build.

## Release builds

For an approved version change, fetch release tags with `git fetch --tags`, then preview `python3 Scripts/version.py --next X.Y.Z`. Add `--write` to update the marketing version and increment the Sparkle build number together. Both must exceed all locally tagged releases. Review and commit the plist before packaging. Version 0.0.1 and build 1 are retired; local test packaging still works without a version change.

Run `sh Scripts/package.sh` on Apple Silicon to build the app and bundled CLI in `.build/dist/`. The script verifies the extracted app and runs the CLI through a symlink. It uses ad hoc signing, not Developer ID signing or notarization. It leaves `.build/Cue.app` untouched.

The **Build macOS release** workflow runs tests and uploads the ZIP and SHA-256 checksum as workflow artifacts. It does not publish a GitHub release. To run the trusted workflow locally with [Arbitre](https://github.com/jdx/arbitre), use `arbitre run release -e workflow_dispatch --in-place --sandbox=off`. SwiftPM needs to create its own sandbox.

### Signing updates

Source builds show **View Releases…** in the menu bar and General settings. Rebuild from source to update them. Packaged builds use Sparkle and show **Check for Updates…** instead. Packaged builds check daily by default. General settings also offers hourly, weekly and manual checks. A dot on the idle menu bar icon and **View Update…** indicate a pending update. Automatic installation is opt-in. Direct downloads and Homebrew use the same ZIP; the cask should declare `auto_updates true`.

After packaging and before tagging, run `sh Scripts/sign-updates.sh` on the signing Mac. It uses the `com.nijaru.Cue` Sparkle key in Keychain to generate `.build/dist/appcast.xml` and verify both signatures. Keep a secure backup of the signing key. Never commit it or send it to CI.

The signed feed must identify `com.nijaru.Cue`. The feed points to the versioned ZIP on GitHub. An approved release must attach the unchanged `appcast.xml` and matching ZIP to the same `v<version>` release. Rebuilding requires signing again. The scripts do not publish anything. Sparkle signatures are separate from Developer ID signing and notarization.

## Tests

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
