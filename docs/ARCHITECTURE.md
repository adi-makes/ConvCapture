# Architecture

**Built so far:** consent with voice samples, recording, crash recovery, transcription, speaker names, replay, corrections, search, sharing and deletion.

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
| `Transcriber` | Recording to timed lines | `SherpaTranscriber`: Parakeet through `sherpa_onnx`, then `Malayalam`: whisper.cpp through `convo_whisper.cpp` |
| `SpeechHost` | Unpack the models, keep the phone working | `ProcessingService.kt`, `SpeechModels.kt` |
| `SentenceFollower` | Which words of the consent sentence have been read, and how much real speech was heard | `SherpaFollower`: a 6 MB streaming model and Silero, reading the sample file as it grows |
| `Player` | Replay from any line or point | Android's MediaPlayer |
| `SpeakerNamer` | Which person is speaking each second | CAM++ through `sherpa_onnx`, inside the transcriber's isolate |
| `SessionStore` | Save, list, recover, delete | One folder per session |

## Pipeline
```
record to disk -> find speech (Silero VAD) -> transcribe each piece in English -> name each phrase -> split into lines -> save
                                              -> hear the parts that are not English again, in Malayalam -> replace their lines -> save
```
- Audio is 16 kHz mono PCM, about 1.9 MB a minute.
- Processing starts after recording, in a worker isolate, outside the UI isolate.
- Speech detection and levelling follow tool/bench/bench.py exactly; change both together.
- No piece is longer than 25 seconds (`capSpans`), and the detector restarts after 25 seconds without a pause. Without both, memory grows until Android ends the app.
- Progress counts finding speech as the first fifth.
- `EnglishWords` judges each 8 seconds by how many words are in a dictionary. Where the English model wrote little or nothing, `MalayalamDetector` judges by the sound after the English step. Stretches to hear again are saved in `transcript.json` as `again` until the Malayalam model has heard them, so this can also resume. If it hears nothing, the first guess stays.
- The English model is freed before the Malayalam one loads.
- Two builds of whisper.cpp are included for 64-bit phones. `malayalam.dart` picks the fast one only if the processor supports it: it would crash older ones.
- whisper.cpp logs are switched off, so nothing said reaches Android's log.
- Finished pieces are saved as they complete, so a killed app continues where it stopped.
- `TranscriptionNotifier` writes one transcript at a time, oldest first, and stops while a recording runs.
- A recording that ends the app twice before its first saved piece is marked `failed` until someone taps Try again.
- Names: every second, two seconds of speech are compared with each voice sample. Changing speaker needs extra evidence (`steadyPath`), and a phrase goes to whoever has most of its words. A weak match stays "Unknown".
- If anyone gave no sample, only clear matches are named, so their words are less often given to others.
- Sharing writes one file to `files/shared/`, the only folder other apps can be given access to. It is replaced by the next share and removed at the next launch or when any conversation is deleted.

## Session folder
```
sessions/<id>/
  session.json      name if given, time, people and when each agreed, marks, state
  voices/           one short sample per person who gave one
  audio.wav         repaired on next launch if the app died while recording
  transcript.json   lines (start, end, text, speaker, edited) how far it got, and what to hear again
```
States today: `consent` (a draft, nothing recorded), `recording`, `recorded` (waiting for its transcript, or getting it), `ready` and `failed`. JSON is written to a temporary file and then renamed, so a crash cannot leave half a file. Deleting a session deletes the folder. Files are read and written one at a time, and details of a finished session change only through `SessionsNotifier.change`, so renaming while a transcript is being written is safe.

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
