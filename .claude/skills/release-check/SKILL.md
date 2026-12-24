---
name: release-check
description: Verify a ConvoCapture release APK is ready to share.
disable-model-invocation: true
---
1. `node tool/verify.mjs` passes and the git tree is as expected.
2. Version bumped in pubspec.yaml; CHANGELOG.md updated.
3. Build `flutter build apk --release --target-platform android-arm64`. If signing is not configured, stop and give the user the steps; never create or read their key.
4. With `aapt2 dump permissions`, confirm INTERNET is absent.
5. Confirm APK size, bundled model checksums and third-party notices.
6. /security has no open high-severity finding.
7. On the user's phone, with their go-ahead: install, airplane mode, record 2+ minutes with 3 speakers and the screen locked, read, share, delete.

Report pass or fail per item with evidence. Publishing needs the user's explicit approval.
