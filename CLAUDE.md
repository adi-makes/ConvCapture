# ConvoCapture

Android-first Flutter app: people agree to be recorded, the phone records the discussion, then turns it into an English and Malayalam transcript with speaker labels. Everything happens on the phone.

## Rules that never bend
- **Free only.** No paid API, service, SDK or account.
- **Offline.** The main manifest must never gain INTERNET. No analytics or crash reporting services.
- **Consent first.** Recording cannot start until every listed person has agreed. No microphone use before a person agrees; voice samples stay in that conversation.
- **Do not lose a recording.** Audio reaches disk continuously; an interrupted session is recoverable.
- **Delete means delete.** Audio, transcript, temp files and exports the app holds.
- Never commit or read signing keys, `.env` or `key.properties`.
- Commit, push or publish only when the user asks. Never commit `.cache/` or model files.

## Where things are
- docs/PLAN.md: scope, phases, status. Check it before starting work.
- docs/ARCHITECTURE.md: layers, pipeline, storage. docs/DESIGN.md: look and wording.
- docs/MODELS.md: speech models and measurements. docs/PRIVACY.md: promises to users.
- docs/DEVELOPMENT.md: setup, commands, troubleshooting, Claude Code environment.

## Stack
Flutter 3.50, Dart 3.14, Kotlin, Gradle 9.5. Material comes from `package:material_ui/material_ui.dart`, not `flutter/material.dart`. Check a package's current API before using it.

## Code
- Feature-first: `lib/features/<feature>/`; shared code only once two features need it.
- Widgets show state and send events. Logic lives in Riverpod notifiers; files, audio and models sit behind small interfaces in `lib/core/`.
- Model and large-file work never runs on the UI isolate.
- Handle errors where the user can act on them; no empty catches; never log names or transcript text.
- Colours and type come from `lib/app/theme.dart`. Red means recording, starting one, or deleting. Light mode only.
- Support 2x text, reduced motion, 48 dp targets and TalkBack.

## Checks
- After a small change: the matching `flutter test test/<file>`.
- At a milestone: `node tool/verify.mjs`.
- Emulator: AVD `ConvoCapture_Test` only. The user's phone is shared with other work, so ask first and batch the checks.
- State what was checked and where. Emulator speed, battery and microphone results prove nothing about phones.

## Delegation
Do small work directly. Delegate only when a task is large, independent, or needs a different model.
- Opus: `principal-architect` (hard decisions), `ui-ux-designer` (all screen design), `security-reviewer`
- Sonnet: `flutter-developer`, `testing-engineer`
- Haiku: `documentation-writer`

Never use Haiku for design, security or debugging. One agent per task; no two agents editing the same files.

## Finish
Update docs and CHANGELOG.md when behaviour changes. When compacting, keep: goal, decisions, changed files, test status, remaining work.
