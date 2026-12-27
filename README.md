# Cue

Cue is a macOS menu bar app for dictation and audio file transcription. All processing runs locally, without an account.

## Features

- Push-to-talk and toggle dictation with a customizable global shortcut.
- Multilingual transcription with automatic language detection.
- Optional filler removal and punctuation cleanup with [Emberon-2](https://huggingface.co/PromethicLabs/Emberon-2).
- Import compatible GGUF models for transcription and cleanup.
- Transcribe audio files from the menu bar or command line.

## Installation

[Download Cue for Apple Silicon](https://github.com/nijaru/cue/releases/download/prebuilt/Cue-prebuilt-macos-arm64.zip) · macOS 15 or later

Unzip the download and drag `Cue.app` to Applications. Open Cue and choose a speech model to download.

The [prebuilt snapshot](https://github.com/nijaru/cue/releases/tag/prebuilt) isn’t notarized. If macOS blocks the first launch, open **System Settings → Privacy & Security**, scroll to **Security**, and click **Open Anyway** next to Cue.

To update, quit Cue and replace it with a fresh download. You can also [build from source](DEVELOPMENT.md#building-cue).

## Models

The app and CLI share models. Both Cohere models also support explicit language selection.

| Model | CLI name | Download |
| --- | --- | ---: |
| [Cohere Transcribe 2 Nano](https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf) (default) | `nano` | 335 MB |
| [Parakeet Ultra](https://huggingface.co/handy-computer/parakeet-ultra-gguf) | `ultra` | 486 MB |
| [Cohere Transcribe 2](https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf) | `full` | 1.4 GB |

## CLI

The bundled CLI runs independently of the app and writes transcripts to standard output. To use it in your current shell:

```sh
export PATH="/Applications/Cue.app/Contents/Helpers:$PATH"
cue models install nano
cue transcribe --model nano recording.m4a > transcript.txt
```

Omit `--model` to use the model selected in the app.

## License

[MIT](LICENSE)
