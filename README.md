# Cue

Cue is a macOS menu bar app for offline dictation and audio file transcription. Requires Apple Silicon and macOS 15 or later.

## Features

- Hands-free and hold-to-talk dictation with a customizable global shortcut.
- Automatic insertion at the cursor, with **Copy Last** and **Paste Last** in the menu bar.
- Optional filler removal and punctuation cleanup with [Emberon-2](https://huggingface.co/PromethicLabs/Emberon-2) or a compatible ChatML GGUF model.
- Audio file transcription from the menu bar or command line.

By default, double-tap right ⌘ to start dictation and tap once to stop. The global shortcut and automatic insertion require Accessibility access.

## Models

The app and CLI share downloaded and imported models. All three built-in models detect the spoken language automatically. The Cohere models also support explicit language selection.

| Model | CLI name | Download |
| --- | --- | ---: |
| [Cohere Transcribe 2 Nano](https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf) (default) | `nano` | 335 MB |
| [Parakeet Ultra](https://huggingface.co/handy-computer/parakeet-ultra-gguf) | `ultra` | 486 MB |
| [Cohere Transcribe 2](https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf) | `full` | 1.4 GB |

## CLI

Packaged builds include `cue` in `Cue.app/Contents/Helpers/`. The CLI runs independently of the app and writes transcripts to standard output.

```sh
cue models install nano
cue transcribe --model nano recording.m4a > transcript.txt
```

Omit `--model` to use the model selected in the app.

## Development

See [Building Cue](DEVELOPMENT.md) for build, signing, and test instructions.

## License

[MIT](LICENSE)
