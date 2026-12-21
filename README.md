# Cue

Dictate into the app you’re using, or transcribe an audio file from the menu bar or terminal. Cue runs on Apple Silicon Macs with macOS 15 or later. Once you download a model, transcription works offline.

## Get started

Cue is currently available from source. With Swift 6 or later installed, run these commands from the repository:

```sh
sh Scripts/build-app.sh
open .build/Cue.app
```

1. Download **Nano** in Cue’s settings. You can switch models later.
2. Allow **Microphone** for recording and **Accessibility** for text insertion and the Return and Escape controls. If macOS asks for **Input Monitoring**, enable it for the global shortcut.
3. Put the cursor in a text field. Double-tap **Right ⌘**, wait for the waveform, then speak.

| While dictating | Action |
| --- | --- |
| Return or keypad Enter | Finish and insert the text without submitting it |
| Right ⌘ once | Finish with the default shortcut |
| Escape | Discard the recording or cancel transcription |
| Hover over the waveform | Show Stop and Discard |

Return and Escape work without modifiers. With Input Monitoring alone, those keys still go to the foreground app. Use the waveform controls instead.

In **Settings → Dictation**, change the shortcut or choose Tap, Hold, or Both. In Hold mode, release the shortcut to finish.

## Where the text goes

Cue inserts the transcript into the editor where you started. It can replace a selection or use the editor’s Paste command. Turn off **Insert at Cursor** to copy instead. If insertion doesn’t work, use **Copy Last** or **Paste Last** from the menu bar.

Audio and transcription stay on your Mac. Cue keeps the latest dictation in memory, not a transcript history. Text copied to the clipboard is available to other apps.

## Choosing a model

Start with Nano. Try Full for accuracy or Ultra for speed. The app and CLI share downloads and the selected model.

| Model | ID | Download |
| --- | --- | ---: |
| [Cohere Transcribe 2 Nano](https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf) · Balanced (default) | `nano` | 335 MB |
| [Parakeet Ultra](https://huggingface.co/handy-computer/parakeet-ultra-gguf) · Fast | `ultra` | 486 MB |
| [Cohere Transcribe 2](https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf) · Quality | `full` | 1.4 GB |

All three detect language automatically. Both Cohere models also support an explicit language in **Settings → Dictation**. The first load may take longer while the system prepares the model.

Choose or drop a compatible GGUF speech model in **Settings → Models**, or import it with the CLI. Cue tests offline transcription before adding the file. Identical files share one entry. Removing a model deletes only Cue’s copy.

**Cleanup** is optional for English live dictation. It uses [Emberon-2](https://huggingface.co/PromethicLabs/Emberon-2) (200 MB) to remove fillers and tidy punctuation. It’s off by default. Cue keeps the original if cleanup times out or changes words beyond limited capitalization and filler edits.

## Transcribe a file

Choose a recording from Cue’s menu or run the CLI without opening the app. Neither requires microphone or Accessibility access.

```sh
swift build --product cue
.build/debug/cue models install nano
.build/debug/cue transcribe --model nano recording.m4a > transcript.txt
```

Run `.build/debug/cue --help` for model management and language options. If you move the executable, keep `CTranscribe.framework` beside it.

## Development and licensing

See [building and testing](DEVELOPMENT.md). Cue uses [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) for speech recognition and [llama.cpp](https://github.com/ggml-org/llama.cpp) for cleanup.

Cue is [MIT licensed](LICENSE). The app includes notices for transcribe.cpp, its dependencies, and llama.cpp. Emberon-2 uses the [LFM Open License](https://huggingface.co/PromethicLabs/Emberon-2#license--attribution), which has commercial revenue restrictions. Model weights are downloaded separately and subject to the terms on their model cards.
