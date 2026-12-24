# Architecture

**Built so far:** consent with voice samples, recording, crash recovery, the conversation list and deletion. Transcription, speaker names and sharing are the agreed design for the coming phases.

## Layers
```
lib/
  app/         theme, shared widgets, dock
  main.dart    startup: reconnects to a running recording first
  features/    home, consent, recording, session, settings
  core/        audio, sessions, providers (session rules live here)
android/       WavRecorder, RecordingService, MainActivity (the bridge)
```
Screens talk to Riverpod notifiers. Notifiers use interfaces in `core/`, so tests can use fakes and later versions can swap models.

| Interface | Job | Version 1 |
|---|---|---|
| `Recorder` | Write audio to disk, report level and interruptions | `NativeRecorder`, talking to `WavRecorder.kt` |
| `Transcriber` | Speech segment to text | Parakeet through `sherpa_onnx` |
| `SpeakerLabeler` | Who spoke when | Pyannote segmentation and CAM++ through `sherpa_onnx` |
| `SessionStore` | Save, list, recover, delete | One folder per session |

## Pipeline
```
record to disk -> find speech (Silero VAD) -> separate speakers -> transcribe each piece -> join into turns -> save
```
- Audio is 16 kHz mono PCM, about 1.9 MB a minute.
- Processing starts after recording, in a worker isolate, one model in memory at a time.
- Finished pieces are saved as they complete, so a killed app continues where it stopped.
- Voice samples name the speakers: each separated voice is compared with the samples using CAM++. A weak match stays "Unknown" instead of guessing.
- The number of people who agreed is a hint for speaker separation, not a fixed count: some may stay silent.

## Session folder
```
sessions/<id>/
  session.json      title, time, people and when each agreed, marks, state
  voices/           one short sample per person who gave one
  audio.wav         repaired on next launch if the app died while recording
  transcript.json   turns: start, end, speaker, text, edited
```
States today: `consent` (a draft, nothing recorded), `recording`, `recorded`. Phase 3 adds `processing`, `ready` and `failed`. JSON is written to a temporary file and then renamed, so a crash cannot leave half a file. Deleting a session deletes the folder.

## Android
- A foreground service of type `microphone`, started while the app is visible because Android forbids starting it from the background.
- `CurrentSessionNotifier` refuses to start or resume unless everyone listed has agreed, whatever the screen shows.
- Pausing closes the microphone completely. The WAV header is refreshed every 5 seconds and repaired at launch.
- Repair and draft clean-up run only at launch, never on a session in use.
- If Android closes the screen but the service lives on, reopening the app returns to the recording.
- A voice sample stops when the app leaves the screen. Recording stops by itself under 100 MB of free space.
- Permissions: microphone, notifications, foreground service, wake lock. Never internet in a release build. Debug builds add it only for Flutter's own tools.
- Calls and lost microphone access pause the recording and say so on screen.
