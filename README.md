# Cue

Local dictation for macOS. Requires macOS 15 or later and Swift 6.

The prototype tests right Command gestures with a menu bar indicator.
It doesn't record audio or transcribe. Monitoring starts off on every launch.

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

## Planned: offline transcription

The first transcription milestone is a local audio file. The menu bar app
and `cue transcribe` will share a Swift library and installed model files.
The initial target is Cohere Transcribe 2 Nano via FluidAudio and Core ML.
After an explicit model download, transcription should work offline with
the app closed and without microphone or keyboard permissions.

Live dictation will use the same engine. Optional cleanup will require a
separate model download.
