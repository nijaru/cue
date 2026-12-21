# Building Cue

Use Swift 6 or later on an Apple Silicon Mac running macOS 15 or later. SwiftPM downloads the pinned transcribe.cpp and llama.cpp frameworks on the first build.

```sh
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

`Scripts/build-app.sh` signs with `CUE_SIGN_IDENTITY` if set, otherwise a local `Cue Local Development` certificate if available, falling back to ad hoc signing (which can reset macOS permissions between builds). Set `CUE_BUILD_CONFIG=release` for a release bundle.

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
