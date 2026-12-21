# Cue

Cue is a menu bar app for offline dictation on macOS. It can also transcribe audio files from the menu bar or the command line.

## Installation

Cue requires an Apple Silicon Mac running macOS 15 or later. Build from source with Swift 6 or later:

```sh
git clone https://github.com/nijaru/cue.git
cd cue
sh Scripts/build-app.sh
open .build/Cue.app
```

On first launch, download [Nano](#models) and allow microphone access. Grant Accessibility access to let Cue insert text at the cursor and handle Return and Escape. If the global shortcut is unavailable, Cue may also ask for Input Monitoring.

## Dictation

Place the cursor in a text field, then double-tap the **right Command key**. Start speaking when the waveform appears.

| While recording | Action |
| --- | --- |
| Return or keypad Enter | Insert the transcript without submitting it |
| Right ⌘ once | Finish dictation with the default shortcut |
| Escape | Discard the recording or cancel transcription |

Without Accessibility access, Return and Escape go to the active app. Hover over the waveform to stop or discard instead.

In **Settings → Dictation**, you can change the shortcut, enable hold-to-talk, or turn off **Insert at Cursor** to copy the transcript instead. Cue keeps only the latest dictation in memory, available from the menu bar under **Copy Last** and **Paste Last**.

## Models

Nano is the default. Choose Ultra for speed or the full Cohere model for accuracy. The app and CLI share the models you download or import in **Settings → Models**.

| Model | CLI name | Download |
| --- | --- | ---: |
| [Cohere Transcribe 2 Nano](https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf) (default) | `nano` | 335 MB |
| [Parakeet Ultra](https://huggingface.co/handy-computer/parakeet-ultra-gguf) | `ultra` | 486 MB |
| [Cohere Transcribe 2](https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf) | `full` | 1.4 GB |

All three detect the spoken language automatically. With either Cohere model, you can also select a language in **Settings → Dictation**.

**Cleanup** uses [Emberon-2](https://huggingface.co/PromethicLabs/Emberon-2) (200 MB) to remove fillers and adjust punctuation in English dictation. It’s off by default and doesn’t apply to audio files.

## CLI

The `cue` command writes the transcript to standard output. It runs independently of the menu bar app and needs no microphone or Accessibility permissions.

```sh
swift build --product cue
.build/debug/cue models install nano
.build/debug/cue transcribe --model nano recording.m4a > transcript.txt
```

Omit `--model` to use the model selected in the app. Run `.build/debug/cue --help` for all commands.

## Development

See [DEVELOPMENT.md](DEVELOPMENT.md) for build, signing, and test instructions.

## License

[MIT](LICENSE)
