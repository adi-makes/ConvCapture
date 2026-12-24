---
name: audio-pipeline
description: Rules for ConvoCapture recording, foreground service, speech models, speaker labels and memory. Load before changing any of them.
---
Read docs/ARCHITECTURE.md (pipeline) and docs/MODELS.md (chosen files, measurements).

Recording
- 16 kHz mono PCM, written to disk continuously. A crash may lose seconds, never the session.
- Start the microphone foreground service while the activity is visible; Android forbids starting it from the background.
- Handle calls, another app taking the microphone, revoked permission and low storage as visible states.

Processing
- Runs after recording, in a worker isolate. Load one model at a time and free it.
- Split speech with VAD; never pass a whole meeting to the recogniser.
- Save progress per chunk so a killed app resumes.
- Timestamps are relative to the recording file, including pauses.

Models
- Pin every file by SHA-256 in tool/models.json. Record the licence and attribution.
- Do not swap a model on published scores. Run tool/bench on distant-microphone audio: some int8 files lose far speech.
- Emulator timing does not predict phone timing.
