# Cue

Local dictation for macOS. Requires macOS 15 or later and Swift 6.

The menu bar app and CLI transcribe local English audio files. The app
also has experimental microphone dictation. Shortcut monitoring starts
off on every launch.

## Development

```sh
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

## Live dictation

Install Nano first (see File transcription). Choose **Allow Microphone…**
in Cue’s menu, then **Start Dictation**. Wait for the stop icon before
speaking. Choose **Stop Dictation** and wait for processing to finish.
**Copy Last** copies the most recent successful dictation. Cue holds it
in memory until replaced or the app quits. It doesn't insert text yet.

Cue requests the default input unless it’s Bluetooth, then prefers a
built-in microphone or another non-Bluetooth input. It won't start if
only Bluetooth inputs are available. Check the microphone indicator
turns off on stop or discard, including during transcription.

## Manual shortcut check

Choose **Enable Shortcut** from the waveform menu. Allow Input Monitoring
if prompted, then quit and reopen Cue and enable the shortcut again. The
listen-only event tap doesn't store keystrokes or suppress input. Builds are
ad hoc signed by default; set `CUE_SIGN_IDENTITY` to an Apple Development
identity for repeat builds. Permissions may reset when ad hoc builds change.

- Open Settings from the menu. Check that Cue has no Dock icon.
- Focus TextEdit. Double-tap right Command. The waveform should become a
  stop icon without moving focus. Speak and tap once to transcribe.
  Press Escape during capture or processing to discard instead. Verify
  Copy Last still offers the prior successful result after cancellation.
- Try left Command, both Commands, Command-C, Command-Tab and Command-click.
  None should toggle the indicator, even after one right Command tap.
- In Settings, try Tap with Double-tap off, Hold, and Both. Hold should
  start capture after about 250 ms and stop on release. A chord after
  that delay should discard the take. Both also accepts the configured taps.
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
