# Cue

Local dictation for macOS. Requires macOS 15 or later and Swift 6.

The menu bar app and CLI transcribe local English audio files. The
right Command shortcut still controls an indicator, not the microphone.
Shortcut monitoring starts off on every launch.

## Development

```sh
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

## Manual shortcut check

Choose **Enable Shortcut** from the waveform menu. Allow Input Monitoring
if prompted, then quit and reopen Cue and enable the shortcut again. The
listen-only event tap doesn't store keystrokes or suppress input. Builds are
ad hoc signed by default; set `CUE_SIGN_IDENTITY` to an Apple Development
identity for repeat builds. Permissions may reset when ad hoc builds change.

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

Choose **Transcribe Audio File…** from the waveform menu. If Nano isn't
installed, choose **Download & Transcribe** to install it (~454 MB).
The result opens in a window. Select text or click **Copy** for the whole
transcript. Cue doesn't paste it into another app or keep a history.
File transcription needs neither Input Monitoring nor microphone access.

The CLI uses the same model files. Run the built executable directly to
avoid SwiftPM dependency resolution while offline:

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
not a separate cleanup model.
