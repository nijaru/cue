# Cue

Local dictation for macOS. Requires macOS 15 or later and Swift 6.

The CLI transcribes local English audio files. The menu bar prototype
tests right Command gestures with an indicator. It doesn't yet record
audio or transcribe. Monitoring starts off on every launch.

## Development

```sh
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

Choose **Enable Shortcut** from the waveform menu. Allow Input Monitoring
if prompted, then quit and reopen Cue and enable the shortcut again. The
listen-only event tap doesn't store keystrokes or suppress input. Builds are
ad hoc signed by default; set `CUE_SIGN_IDENTITY` to an Apple Development
identity for repeat builds. Permissions may reset when ad hoc builds change.

## Manual shortcut check

- Open Settings from the menu. Check that Cue has no Dock icon.
- Focus TextEdit. Double-tap right Command. The waveform should become a
  stop icon without moving focus. Tap once or press Escape to reset it.
- Try left Command, both Commands, Command-C, Command-Tab and Command-click.
  None should toggle the indicator, even after one right Command tap.
- In Settings, try Tap with Double-tap off, Hold, and Both. Hold should
  light the indicator after about 250 ms and clear it on release. A chord
  after that delay should cancel it. Both also accepts the configured taps.
- Check sleep/wake during a hold and verify the next gesture still works.

## File transcription

Build once, then run the executable directly to avoid SwiftPM dependency
resolution while offline:

```sh
swift build --product cue
.build/debug/cue models install nano  # ~454 MB from Hugging Face
.build/debug/cue transcribe recording.m4a > transcript.txt
```

Installation verifies a pinned set of Cohere Transcribe 2 Nano q8 files
under `~/Library/Application Support/Cue/Models/`. Run the install command
again to check or repair them. Transcription never downloads models or
requires the app, microphone, or Input Monitoring. Text goes to stdout;
diagnostics go to stderr. Failures exit nonzero.

CueCore decodes up to one hour of audio into memory and uses FluidAudio's
multi-window Core ML recognizer in English clean mode. This is recognition,
not a separate cleanup model. The file picker and live capture are planned.
