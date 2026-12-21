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
macOS `say` clip through file and microphone-buffer recognition with the
same resident Nano model, and checks delivery to a fake editor.
It doesn't open the microphone, monitor input, or interact with other apps.

## Live dictation

Open **Set Up Dictation…** from the menu bar to allow microphone access
and install Nano if needed. Those are the only requirements for
**Start Dictation** and **Copy Last**. Allow Accessibility in Settings
for automatic insertion and Paste Last.

Choose **Start Dictation**. Wait for the floating level meter before speaking.
Hover over the pill to reveal the red Stop button and × to discard.
You can also choose **Stop Dictation** from the menu. Release a held
shortcut to transcribe. A slow transcription reveals its Cancel control.
Cue first tries to replace the selection in the original, still-focused
editor. If direct replacement isn't supported, Cue copies the text and
tries the editor’s **Edit → Paste** command. It never simulates keystrokes
or presses Return. Multiline dictation is copy-only.

In **Settings → Dictation → Output**, choose **Insert at cursor** or
**Copy to clipboard**. The latter never tries to edit the app. Cue also
copies if the editor is unavailable. Automatic copying skips detected secure fields and won't
overwrite something you copied during dictation. **Copy Last** and
**Paste Last** let you recover the last result until it's replaced or Cue
quits. Paste Last targets the currently focused editor.

Consecutive dictations in the same editor get a separating space when
needed. Cue checks the caret where available, without reading surrounding
text. Typing, clicking, switching apps or copying breaks the sequence.
Copy Last keeps the original text without the added space.

Automatic uses the default input unless it’s Bluetooth, then prefers a
built-in microphone or another non-Bluetooth input. Select a specific
microphone in Settings to override this, including Bluetooth. Cue won't
silently substitute another device if it disconnects. Check the microphone indicator
turns off on stop or discard, including during transcription.

In **Settings → Dictation**, turn on **Lower volume** to reduce system
playback to a percentage of its original volume. Click the muted speaker
to mute instead. Cue attempts to restore the original device on stop or
discard without overriding manual edits. **Start sound** previews your selection
and plays once when the microphone is ready. Choose Soft, Wood or Lift,
or leave it **Off** (the default).

Live takes shorter than 150 ms or effectively silent skip inference.
Cue trims only quiet edges, keeping 200 ms of context and internal pauses.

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
  With all other Cue windows closed, dictate twice in a row. Dismissing
  the pill after the first take must not quit Cue or disable its shortcut.
- In a scratch TextEdit document, check insertion and selection replacement.
  Change focus to a second document before stopping: neither document
  should change. Check the result was copied. Try Paste Last in the second
  document. Repeat while copying something else during the take: Cue should
  preserve the newer clipboard contents. Verify Copy Last recovers the text.
- Try left Command, both Commands, Command-C, Command-Tab and Command-click.
  None should toggle the indicator, even after one right Command tap.
- In Settings, try Tap with Double-tap off, Hold, and Both. In Hold mode,
  keep the shortcut down while speaking; double taps are ignored. Hold should
  start capture after about 250 ms and stop on release. Once the meter
  appears, scrolling or clicking Stop shouldn't discard the take. A keyboard
  chord should still discard it. Both also accepts the configured taps.
- Check sleep/wake during a hold and verify the next gesture still works.

## Speech models

**Settings → Models** and the CLI share the selected recognizer and its installed files.
Nano q8 (454 MB) is the default. Parakeet Ultra (632 MB) is an optional
alternative. **Download** installs a model; **Use** loads it before changing
the selection. The app preloads the installed selection at launch, warms it
again at capture start and releases it after 15 minutes idle or on memory
pressure. No microphone is opened for preloading. File and live jobs use
one recognizer in turn. A take keeps the model selected when it started.

**Import Model…** copies a matching folder without modifying the source.
Choose the [Nano q8 folder](https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml/tree/e7abe35295a4d6e7cea3d8c81655f7223f10b31f/q8)
containing `vocab.json` or the [Ultra folder](https://huggingface.co/FluidInference/parakeet-ultra-coreml/tree/95eaa59a39d4394f047a4dc5cce480388a60d1b6)
containing `parakeet_vocab.json` and its compiled model directories. Cue
verifies the pinned files before installing. Arbitrary weights aren't supported.

## File transcription

Choose **Transcribe Audio File…** from the waveform menu. If the selected
model isn't installed, choose **Download & Transcribe** to install it.
The result opens in a window. Select text or click **Copy** for the whole
transcript. Cue doesn't paste it into another app or keep a history.
File transcription needs neither Input Monitoring nor microphone access.

The CLI uses the same model files. Run the built executable directly to
avoid SwiftPM dependency resolution while offline:

```sh
swift build --product cue
.build/debug/cue models list
.build/debug/cue models install nano  # or ultra
.build/debug/cue models select nano
# Alternatively: .build/debug/cue models import /path/to/model-folder
.build/debug/cue transcribe recording.m4a > transcript.txt
```

Installation verifies a pinned set of model files
under `~/Library/Application Support/Cue/Models/`. Run the install command
again to check or repair them. Transcription never downloads models or
requires the app, microphone, or Input Monitoring. Text goes to stdout;
diagnostics go to stderr. Failures exit nonzero.

CueCore decodes up to one hour of audio into memory and runs FluidAudio
locally with Core ML. Nano uses English clean decode. Neither recognizer
runs a separate cleanup model.
