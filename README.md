# Cue

On-device dictation for Apple Silicon Macs. Requires macOS 15 or later and Swift 6.

Cue provides a menu bar app and a standalone CLI that share one local speech model library. All audio capture and transcription stay on your Mac.

## Build & Run

```sh
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

`Scripts/build-app.sh` signs with `CUE_SIGN_IDENTITY` if set, otherwise a local `Cue Local Development` certificate if available, falling back to ad hoc signing (which can reset macOS permissions between builds). Set `CUE_BUILD_CONFIG=release` for a release bundle.

On first launch, **Dictation** opens if setup is incomplete. Download Nano, or choose another model. Allow microphone access when you're ready to dictate. No model downloads automatically.

Optional offline integration tests use installed models and synthetic speech. Enable only the models you've installed:

```sh
CUE_TEST_NANO=1 swift test
CUE_TEST_FULL=1 swift test --filter fullPreservesInstructionsAcrossPauses
CUE_TEST_ULTRA=1 swift test --filter failedUltraSwitch  # requires Nano too
```

## Dictation

- **Default shortcut:** double-tap Right ⌘ (configurable in **Settings → Dictation** to Tap, Hold, or Both with a left or right modifier, function key, or key combination).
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

For Accessibility or Input Monitoring, click **Allow…**, drag the Cue icon from the floating panel into System Settings, then enable it. File transcription and the CLI need none of these permissions.

## Models

Built-in models (shared between the app and CLI under `~/Library/Application Support/Cue/Models/`):

| Model | ID | Download | Runtime |
| --- | --- | ---: | --- |
| [Cohere Transcribe 2 Nano](https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml) · Balanced (default) | `nano` | 454 MB | Core ML |
| [Parakeet Ultra](https://huggingface.co/FluidInference/parakeet-ultra-coreml) · Fast | `ultra` | 632 MB | Core ML |
| [Cohere Transcribe 2](https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf) · Quality | `full` | 1.4 GB | transcribe.cpp Q4_K_M |

All three detect language automatically. Both Cohere models also support an explicit language in **Settings → Dictation**. The first load may take longer while the system prepares the model.

You can also import local FluidAudio-compatible Core ML exports with supported component layouts via **Settings → Models** (button or folder drop) or the CLI. Cue validates and copies imported models without modifying your source folder.

## CLI

```sh
swift build --product cue
.build/debug/cue models list
.build/debug/cue models install nano    # or ultra, full
.build/debug/cue models select nano
.build/debug/cue models import /path/to/model-folder
.build/debug/cue models remove <id>
.build/debug/cue transcribe recording.m4a > transcript.txt
.build/debug/cue transcribe --model nano --language en recording.m4a
# Overrides apply to this file only. Defaults: selected model, automatic language.
```

Text goes to stdout, diagnostics to stderr, and failures exit nonzero. Keep `CTranscribe.framework` alongside the CLI executable if moving it out of the build folder.

## License

Cue is [MIT licensed](LICENSE). [FluidAudio](https://github.com/FluidInference/FluidAudio) and [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) retain their own licenses. Model weights are downloaded separately and subject to the terms on their model cards.
