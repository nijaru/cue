# Cue

Cue is a macOS menu bar app for offline dictation and audio file transcription. Requires Apple Silicon and macOS 15 or later.

## Features

- Hands-free dictation (double-tap right ⌘ to start, tap once to stop) or hold-to-talk.
- Insert at the cursor or copy to the clipboard. Return finishes dictation without submitting the text; Escape cancels.
- Recover the last dictation with **Copy Last** or **Paste Last**. Cue keeps only the latest result in memory.
- Local speech detection to skip silent recordings.
- Optional cleanup for live dictation with [Emberon-2](https://huggingface.co/PromethicLabs/Emberon-2) or a compatible ChatML GGUF model.
- Audio file transcription from the menu bar or command line.

The global shortcut, keyboard controls, and cursor insertion require Accessibility access. File transcription needs neither Accessibility nor microphone access.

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
