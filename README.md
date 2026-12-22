# Cue

Cue is a menu bar app for offline dictation on macOS. It can also transcribe audio files from the menu bar or the command line.

## Installation

Cue requires an Apple Silicon Mac running macOS 15 or later. Move `Cue.app` to Applications and open it. To build the app and CLI from source, see [Building Cue](DEVELOPMENT.md#building-cue).

Packaged builds include the `cue` command. To make it available in your shell, link it into a directory on your `PATH`, such as `~/.local/bin`:

```sh
mkdir -p ~/.local/bin
ln -s /Applications/Cue.app/Contents/Helpers/cue ~/.local/bin/cue
```

On first launch, download a [model](#models) and allow microphone access. Grant Accessibility access for the global shortcut, insertion at the cursor, and Return and Escape controls.

## Dictation

Place the cursor in a text field, then double-tap the **right Command key**. Start speaking when the waveform appears.

| While recording | Action |
| --- | --- |
| Return or keypad Enter | Insert the transcript without submitting it |
| Right ⌘ once | Finish dictation with the default shortcut |
| Escape | Discard the recording or cancel transcription |

Without Accessibility access, Return and Escape go to the active app. Hover over the waveform to stop or discard instead.

In **Settings → Dictation**, you can change the shortcut, enable hold-to-talk, or turn off **Insert at Cursor** to copy the transcript instead. Cue keeps only the latest dictation in memory, available from the menu bar under **Copy Last** and **Paste Last**.

Cue inserts text with ⌘V. It saves the clipboard just before pasting, so you can copy while dictating. After a read, Cue restores that copy unless you’ve copied something newer. If the editor or selection changed during dictation, Cue copies the transcript instead of pasting it. If nothing reads the transcript within two seconds, Cue leaves it on the clipboard for manual pasting. If Cue can’t safely save the clipboard, use **Copy Last** instead. Cue never sends Return.

If background noise shows up as extra words, start a recording and open **Settings → Dictation → Recording → Change…**. Choose **Voice Isolation** in Control Center, then check **Active Mic Mode** in Cue. The active mode can differ from your preference depending on the microphone. Press Escape to discard the test recording.

## Models

The app and CLI share the models you download or import in **Settings → Models**.

| Model | CLI name | Download |
| --- | --- | ---: |
| [Cohere Transcribe 2 Nano](https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf) (default) | `nano` | 335 MB |
| [Parakeet Ultra](https://huggingface.co/handy-computer/parakeet-ultra-gguf) | `ultra` | 486 MB |
| [Cohere Transcribe 2](https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf) | `full` | 1.4 GB |

All three detect the spoken language automatically. With either Cohere model, you can also select a language in **Settings → Dictation**.

**Cleanup** is off by default and applies only to live dictation. [Emberon-2](https://huggingface.co/PromethicLabs/Emberon-2) (200 MB) removes fillers and adjusts punctuation in English.

For other languages, import a compatible ChatML GGUF model under **Settings → Models → Cleanup**, click **Use**, then enable **Cleanup** in Dictation. Cue asks imported models to correct punctuation without removing words. If the result changes the wording or takes too long, Cue keeps the original transcript.

## CLI

The `cue` command writes the transcript to standard output. It runs independently of the menu bar app and needs no microphone or Accessibility permissions.

```sh
cue models install nano
cue transcribe --model nano recording.m4a > transcript.txt
```

Omit `--model` to use the model selected in the app. Use `cue transcribe --help` or `cue models --help` for command details. Generate shell completions with `cue --generate-completion-script zsh` (also supports `bash` and `fish`).

## Development

See [DEVELOPMENT.md](DEVELOPMENT.md) for build, signing, and test instructions.

## License

[MIT](LICENSE)
