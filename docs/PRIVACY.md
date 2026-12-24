# Privacy

These are the promises version 1 makes. "Enforced" means a check exists today; "Planned" means the feature is not built yet.

| Promise | How | State |
|---|---|---|
| Nothing is sent over the internet | The main manifest removes the INTERNET permission, even if a plugin adds it | Enforced by `test/privacy_manifest_test.dart`; the final APK is checked before release |
| Recordings stay out of cloud backup and phone transfer | Backup is off and all app data is excluded | Enforced by the same test |
| Nobody is recorded before agreeing | Start is locked until every listed person agrees; names and times are saved with the session | Enforced by `test/session_test.dart` |
| Voice samples are taken only after a person agrees, and can be skipped | The microphone opens after the "I agree" tap. The words read are recognised on the phone and not saved as text | Enforced by `test/consent_flow_test.dart` |
| Voice samples are used only to name speakers in that one conversation | Stored in its folder, never reused for other conversations, never in a shared file | Built; `test/privacy_manifest_test.dart` checks that only the export folder can be shared |
| Transcripts are written on the phone | The speech model is inside the app, which has no internet permission | Built, checked on the emulator |
| Everyone can see it is on | Full-screen red display and a notification while recording (Android lets people refuse or swipe it away) | Built, checked on the emulator |
| People can change their mind | Stop and delete from the recording screen | Built |
| Deleting removes everything | The session folder, including voice samples, and any exported file are removed | Enforced by `test/session_test.dart` and `test/export_test.dart` |
| Sharing is deliberate | Only the share button sends anything out, through Android's share sheet. The recording is never included | Built, checked on the emulator |

## Limits to be honest about
- The app only knows about people who are listed. The organiser must include everyone in the room.
- Tapping "I agree" records agreement; it does not verify identity. It is not legal advice, and rules on recording differ by place.
- A voice sample can identify a person, so it is more sensitive than ordinary audio. That is why it stays inside one conversation.
- Names come from comparing voices and can be wrong, most often when people talk over each other. Check them before sharing.
- A shared file is outside the app's control and cannot be recalled.
- Someone with the unlocked phone can open the recordings.
