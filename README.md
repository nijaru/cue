# Cue

Cue is a macOS menu bar app for dictation and audio file transcription. All processing runs locally, without an account.

## Features

- Push-to-talk and toggle dictation with a customizable global shortcut.
- Multilingual transcription with automatic language detection.
- Optional filler removal and punctuation cleanup with [Emberon-2](https://huggingface.co/PromethicLabs/Emberon-2).
- Import compatible GGUF models for transcription and cleanup.
- Transcribe audio files from the menu bar or command line.

## Installation

Requires macOS 15 or later on Apple Silicon.

[Build from source](DEVELOPMENT.md#building-cue) · [GitHub Releases](https://github.com/nijaru/cue/releases)

## Models

The app and CLI share models. Both Cohere models also support explicit language selection.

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

## License

[MIT](LICENSE)
