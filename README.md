# Cue

Local dictation for macOS. Requires macOS 15 or later and Swift 6.

The menu bar app and CLI transcribe local English audio files. The app
also has experimental microphone dictation. The default shortcut is a
double-tap of right Command.

## Development

```sh
swift test
sh Scripts/build-app.sh
open .build/Cue.app
```

The regular tests simulate microphone and editor events. With Nano already
installed, run the optional speech test:

```sh
CUE_TEST_NANO=1 swift test --filter offlineDictation
```

It simulates a Right Command press, runs the Hold timer, passes a short
macOS `say` clip through the capture code and Nano, and checks delivery
to a fake editor.
It doesn't open the microphone, monitor input, or interact with other apps.

## Live dictation

Open **Set Up Dictation…** from the menu bar to allow microphone access
and install Nano if needed. Those are the only requirements for
**Start Dictation** and **Copy Last**. Allow Accessibility in Settings
for automatic insertion and Paste Last.

Choose **Start Dictation**. Wait for the floating level meter before speaking.
Click the red stop button on the meter or choose **Stop Dictation**.
Click × to discard instead.
Cue replaces the current selection in the original
editor only if it's still focused and supports direct text replacement.
It skips secure fields and doesn't send keystrokes or press Return.

**Paste Last** targets the currently focused editor. Both actions use
Accessibility, not the clipboard. For unsupported editors, including some
terminals, use **Copy Last** and paste manually. The last successful
dictation stays in memory until replaced or the app quits.

Automatic uses the default input unless it’s Bluetooth, then prefers a
built-in microphone or another non-Bluetooth input. Select a specific
microphone in Settings to override this, including Bluetooth. Cue won't
silently substitute another device if it disconnects. Check the microphone indicator
turns off on stop or discard, including during transcription.

## Manual shortcut check

Missing permissions appear at the top of Settings. For Accessibility or
Input Monitoring, click **Allow…** and drag Cue from the floating card
into the list in System Settings, or turn on the existing entry. If an
older build signed with a different identity is already enabled, remove
that entry before dragging in the new copy. Reopen Cue if macOS asks.

Once authorized and ready to record, Cue activates the shortcut on launch.
Click the shortcut in Settings to record a left or right modifier,
a function key, or a key combination. Escape cancels editing. Clear
the shortcut with × for menu-only dictation. Choose an unused combination:
Cue's listen-only tap doesn't suppress shortcuts in other apps.

The build script uses `CUE_SIGN_IDENTITY` if set, otherwise a local
code-signing identity named `Cue Local Development` if available. It falls
back to ad hoc signing, which can reset permissions when the build changes.
The script doesn't create certificates or change trust settings.

- With **Always show in Dock** off, check that opening Settings or a
  transcript shows Cue in the Dock and closing the last window hides it.
  The floating meter shouldn't trigger a Dock icon. At least one of
  the menu bar and Dock switches stays on. Launch at login is opt-in.
- Focus TextEdit. Double-tap right Command. The waveform should become a
  stop icon without moving focus. Speak and tap once to transcribe.
  Press Escape during capture or processing to discard instead. Verify
  Copy Last still offers the prior successful result after cancellation.
- In a scratch TextEdit document, check insertion and selection replacement.
  Change focus to a second document before stopping: neither document
  should change. Try Paste Last in the second document. Check that the
  clipboard remains untouched until you explicitly use Copy Last.
- Try left Command, both Commands, Command-C, Command-Tab and Command-click.
  None should toggle the indicator, even after one right Command tap.
- In Settings, try Tap with Double-tap off, Hold, and Both. In Hold mode,
  keep the shortcut down while speaking; double taps are ignored. Hold should
  start capture after about 250 ms and stop on release. Once the meter
  appears, scrolling or clicking Stop shouldn't discard the take. A keyboard
  chord should still discard it. Both also accepts the configured taps.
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
multi-window Core ML recognizer in English. The CLI and app use Nano’s
clean decode without a separate cleanup model.
