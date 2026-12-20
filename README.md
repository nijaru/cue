# Cue

Local dictation for macOS. Requires macOS 15 or later and Swift 6.

The current prototype has a menu bar item and persistent shortcut settings.
It doesn't listen for keys, record audio, or transcribe yet.

## Development

```sh
swift run Cue
swift test
```

Open Settings from the waveform menu.

## First dictation

Double-tap right Command to start, tap once to finish, or press Escape to
discard. Using Command with another key must never count as a tap.

The first end-to-end test will use Cohere Transcribe 2 Nano in clean mode
through FluidAudio. Compare it with Parakeet Ultra and Cohere Transcribe 2
on the same recordings before choosing a default. Fetch pinned model files
from Hugging Face and run inference offline.
