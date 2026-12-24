# Plan

## Version 1: free, offline, English

| Phase | Finished when | Status |
|---|---|---|
| 0. Setup | Empty app runs; Claude Code environment works | Done |
| 1a. Screen design | The user approves [the prototype](design/prototype.html) | Done: version 2 approved 2026-12-24 |
| 1b. Speech model | Accuracy compared on a computer; speed and memory checked on the phone | Computer part done; phone part waiting |
| 2. Recording | Consent with voice samples, recording and recovery survive a locked screen, a call and a force-close | Built. Locked screen, force-close and swiping away pass on the emulator; real voices and a real call need the phone |
| 3. Transcription | A real discussion becomes an editable transcript with replay and search | Built. Works on the emulator with real meeting audio; phone speed and memory not measured |
| 4. Speakers and sharing | A 3+ speaker session is named from the voice samples and shared | Built. Works on the emulator with a four-person meeting; real voices need the phone |
| 5. Release | Signed APK; a non-technical person is set up in under 5 minutes | Not started |

Phone checks: one short session for 1b, one before release. Everything else uses the emulator.

If time runs short, cut search first, then marked moments. Never consent or recording reliability.

## Acceptance test
On a real phone in airplane mode: 3 or more people agree, talk for 2+ minutes with the screen locked for part of it, then the organiser reads, corrects, shares and deletes the result.

## Later versions
All free and on the phone.
- **1.1 Malayalam-English:** convert and test Whisper Small Manglish. Its author reports 44% word error, so it may need fine-tuning.
- **1.2 Summaries:** optional Gemma 4 E2B, about 2.5 GB, for phones with 8 GB of RAM or more. How to deliver it without internet permission is undecided.
- **1.3 Publishing:** save notes automatically to a folder the organiser picks.

## Decisions
| Date | Decision | Why |
|---|---|---|
| 2026-12-24 | No paid services of any kind | User's rule |
| 2026-12-24 | English only in version 1 | Quality first; Manglish models are not good enough yet |
| 2026-12-24 | Models ship inside the APK | Keeps the app free of internet permission. Cost: a large download |
| 2026-12-24 | GitHub Releases, not Play Store | The Play Store charges a registration fee |
| 2026-12-24 | Minimal Apple-inspired design, light mode only, black, red and green | User's choice |
| 2026-12-24 | Each person gives a short voice sample when agreeing | Names the speakers automatically; the spoken sentence also records consent. Skippable, and deleted with the conversation |
| 2026-12-24 | Own small Kotlin recorder instead of the `record` package | One WAV file across pauses, crash repair, a true microphone-off pause and call detection, with one dependency fewer |
| 2026-12-24 | Android 10 or newer | Needed to detect a call silencing the microphone, so silence is never saved as if it were speech |
| 2026-12-24 | Models are packed compressed and unpacked on first use | Smaller download; the speech engine needs real files. Uses about 1.2 GB of storage in total |
| 2026-12-24 | Transcripts give way to a new recording | A phone may not manage both, and a lost recording cannot be repeated |
| 2026-12-24 | Compare each two seconds with the voice samples, instead of separating speakers first | As accurate or better in our test, one model fewer, and works piece by piece, so it can resume |
| 2026-12-24 | One folder of files per session; no database or router package | Easy recovery and complete deletion; four screens do not need more |
