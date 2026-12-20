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

## First dictation

Double-tap right Command to start, tap once to finish, or press Escape to
discard. Using Command with another key must never count as a tap.

The first end-to-end test will use Cohere Transcribe 2 Nano in clean mode
through FluidAudio. Compare it with Parakeet Ultra and Cohere Transcribe 2
on the same recordings before choosing a default. Fetch pinned model files
from Hugging Face and run inference offline.
