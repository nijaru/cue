# Cue

Local, on-device dictation for macOS. Requires macOS 15 or later and Swift 6.

Cue provides a menu bar app and a standalone CLI that share one local speech model library. All audio capture and transcription stay on your Mac.

## Build & Run

```sh
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

`Scripts/build-app.sh` signs with `CUE_SIGN_IDENTITY` if set, otherwise a local `Cue Local Development` certificate if available, falling back to ad hoc signing (which can reset macOS permissions between builds). Set `CUE_BUILD_CONFIG=release` for a release bundle.

To run the optional offline Nano dictation integration test (requires Nano installed):

```sh
CUE_TEST_NANO=1 swift test --filter offlineDictation
```

## Dictation

- **Default shortcut:** double-tap Right ⌘ (configurable in **Settings → Dictation** to Tap, Hold, or Both with any modifier, function key, or key combination).
- **Escape** discards an active recording or transcription.
- **Hover** over the floating waveform pill to reveal Stop and Discard controls.
- **Delivery:** replaces the selection in the original focused editor when supported, falling back to the editor's **Edit → Paste** command or the clipboard without simulating keystrokes. Consecutive takes in the same editor insert a separating space automatically.
- **Recovery:** **Copy Last** and **Paste Last** keep the most recent result in memory without writing a transcript archive.
- **Audio:** Automatic input prefers a non-Bluetooth microphone when the system default is a headset. Optional volume lowering and a microphone-ready sound are configurable in **Settings → Dictation**.

### Permissions

Missing permissions appear at the top of **Settings → Dictation**:

- **Microphone** — required for live dictation.
- **Accessibility** — enables automatic text insertion and Paste Last (and may also authorize the global shortcut).
- **Input Monitoring** — enables the global shortcut in other apps when Accessibility alone does not.

File transcription and the CLI require no permissions.

## Models

Built-in models (shared between the app and CLI under `~/Library/Application Support/Cue/Models/`):

- **Nano q8** (454 MB) — default Cohere Transcribe 2 Nano Core ML recognizer.
- **Parakeet Ultra** (632 MB) — optional Parakeet TDT recognizer.

You can also import local FluidAudio-compatible Core ML exports (**Cohere Transcribe** or **Parakeet TDT** with vocabulary JSON) via **Settings → Models** (button or folder drop) or the CLI. Cue validates and copies imported models without modifying your source folder.

## CLI

```sh
swift build --product cue
.build/debug/cue models list
.build/debug/cue models install nano    # or ultra
.build/debug/cue models select nano
.build/debug/cue models import /path/to/model-folder
.build/debug/cue models remove <id>
.build/debug/cue transcribe recording.m4a > transcript.txt
.build/debug/cue transcribe --model nano --language en recording.m4a
# Overrides apply to this file only. Defaults: selected model, automatic language.
```

Text goes to stdout, diagnostics to stderr, and failures exit nonzero.
