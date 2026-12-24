# Architecture

**Built so far:** consent with voice samples, recording, crash recovery, transcription, replay, corrections, search and deletion. Speaker names and sharing are the agreed design for the coming phases.

## Layers
```
lib/
  app/         theme, shared widgets, dock
  main.dart    startup: reconnects to a running recording first
  features/    home, consent, recording, session, settings
  core/        audio, sessions, speech, providers (session rules live here)
android/       WavRecorder, RecordingService, ProcessingService, SpeechModels, Player,
               MainActivity (the bridge)
```
Screens talk to Riverpod notifiers. Notifiers use interfaces in `core/`, so tests can use fakes and later versions can swap models.

| Interface | Job | Version 1 |
|---|---|---|
| `Recorder` | Write audio to disk, report level and interruptions | `NativeRecorder`, talking to `WavRecorder.kt` |
| `Transcriber` | Recording to timed lines | `SherpaTranscriber`: Parakeet through `sherpa_onnx` |
| `SpeechHost` | Unpack the models, keep the phone working | `ProcessingService.kt`, `SpeechModels.kt` |
| `Player` | Replay from any line | Android's MediaPlayer |
| `SpeakerLabeler` | Who spoke when | Pyannote segmentation and CAM++ through `sherpa_onnx` |
| `SessionStore` | Save, list, recover, delete | One folder per session |

## Pipeline
```
record to disk -> find speech (Silero VAD) -> separate speakers -> transcribe each piece -> join into turns -> save
```
- Audio is 16 kHz mono PCM, about 1.9 MB a minute.
- Processing starts after recording, in a worker isolate, one model in memory at a time.
- Speech detection and levelling follow tool/bench/bench.py exactly; change both together.
- Finished pieces are saved as they complete, so a killed app continues where it stopped.
- `TranscriptionNotifier` writes one transcript at a time, oldest first, and stops while a recording runs.
- A recording that ends the app twice before its first saved piece is marked `failed` until someone taps Try again.
- Voice samples name the speakers: each separated voice is compared with the samples using CAM++. A weak match stays "Unknown" instead of guessing.
- The number of people who agreed is a hint for speaker separation, not a fixed count: some may stay silent.

## Session folder
```
sessions/<id>/
  session.json      title, time, people and when each agreed, marks, state
  voices/           one short sample per person who gave one
  audio.wav         repaired on next launch if the app died while recording
  transcript.json   lines (start, end, text, edited) and how far it got; speakers in phase 4
```
States today: `consent` (a draft, nothing recorded), `recording`, `recorded` (waiting for its transcript, or getting it), `ready` and `failed`. JSON is written to a temporary file and then renamed, so a crash cannot leave half a file. Deleting a session deletes the folder.

## Android
- A foreground service of type `microphone`, started while the app is visible because Android forbids starting it from the background.
- `CurrentSessionNotifier` refuses to start or resume unless everyone listed has agreed, whatever the screen shows.
- Pausing closes the microphone completely. The WAV header is refreshed every 5 seconds and repaired at launch.
- Repair and draft clean-up run only at launch, never on a session in use.
- If Android closes the screen but the service lives on, reopening the app returns to the recording.
- A voice sample stops when the app leaves the screen. Recording stops by itself under 100 MB of free space.
- One Flutter engine lives as long as the process, so transcripts continue after the app is swiped away.
- Transcripts run in a `dataSync` foreground service. Android 15 and later allow six hours of that a day.
- Permissions: microphone, notifications, foreground service (microphone and data sync), wake lock. "Data sync" is Android's name for the category that covers local file processing; nothing is sent. Never internet in a release build. Debug builds add it only for Flutter's own tools.
- Calls and lost microphone access pause the recording and say so on screen.
