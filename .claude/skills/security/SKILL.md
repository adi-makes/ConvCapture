---
name: security
description: Privacy and security review of ConvoCapture against the promises in docs/PRIVACY.md.
context: fork
agent: security-reviewer
disable-model-invocation: true
---
Review ConvoCapture against docs/PRIVACY.md. Focus: $ARGUMENTS (everything if blank).
Inspect source, both manifests, the merged release manifest if one is built, pubspec.lock and `git ls-files`.
