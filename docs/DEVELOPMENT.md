# Development

## Set up
You need Flutter 3.50 or newer, Android Studio with the Android 37 platform and command-line tools, Node 20.11 or newer, and Git.

```powershell
flutter doctor --android-licenses
flutter pub get
node tool/verify.mjs
```

`flutter doctor` also reports Chrome and Visual Studio as missing. This project does not need them.

## Run
The project has its own emulator, `ConvoCapture_Test`: Android 37 with 4 GB of RAM, because the speech model needs about 1.4 GB. It was made from the Pixel 9a profile in Android Studio's Device Manager.

```powershell
flutter emulators --launch ConvoCapture_Test
flutter run -d emulator-5554
```

Laptops with 16 GB of RAM: do not run the emulator, an Android build and the benchmark together.

## Speech models
The models are too large for Git. Fetch them once (about 1.5 GB, checked against `tool/models.json`). This also fetches the source of whisper.cpp, which every Android build needs, and shrinks the Malayalam model from 967 MB to 175 MB:

```powershell
node tool/get_models.mjs
```

Release builds include them automatically. Debug builds leave them out to stay quick, so copy them to the emulator after installing the app, and again if you uninstall it:

```powershell
node tool/push_models.mjs
```

Without them a debug build says "The transcript stopped". To measure on a phone, use `flutter build apk --profile --target-platform android-arm64`, install it, and pass the phone's id from `adb devices` to `push_models.mjs`. Debug and profile builds carry Flutter's own INTERNET permission; release builds do not. For the phone:

```powershell
flutter build apk --release --target-platform android-arm64
```

## Check

| Command | What it does |
|---|---|
| `flutter test test/<file>` | One test file, after a small change |
| `node tool/verify.mjs` | Formatting, analysis, all tests and hook checks, at the same time |
| `node tool/test_hooks.mjs` | Only the Claude Code hooks |

The emulator is fine for screens, storage and recovery. Its microphone is silent, so voice samples time out there: use "Skip the voice sample". Speed, battery, sound and long screen-locked recording need a real phone.

## Benchmark speech models
This runs on the computer with public meeting audio. See [MODELS.md](MODELS.md) for sources and results. Files live in `.cache/`, which git ignores.

```powershell
.cache/venv/Scripts/python tool/bench/bench.py .cache/models/v2 5
```

## Troubleshooting
**"Gradle threw an error while downloading artifacts"**: read the lines above it. If it is `ConnectException` for the Gradle file itself, download that file in a browser from the address in `android/gradle/wrapper/gradle-wrapper.properties`, compare its SHA-256 with the one Gradle publishes, and put the zip in the matching folder under `%USERPROFILE%\.gradle\wrapper\dists\`.

**"Android sdkmanager did not install NDK"**: Google's new tool misreads the package name on Windows. Install it directly (713 MB):

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\cmdline-tools\latest\bin\android.exe" --no-metrics sdk install "ndk/28.2.13676358"
```

**A command piped through `tail` looks successful after failing**: the exit code is `tail`'s. Use `set -o pipefail`.

## Claude Code environment
Start Claude Code in this folder and describe the work. It reads [CLAUDE.md](../CLAUDE.md) each session.

**Models.** Sonnet is the project default, set in `.claude/settings.json`. Agents carry their own model, which is how work reaches Opus or Haiku automatically. Nothing can switch the main conversation's model by itself; use `/model` for that.

| Agent | Model | Use |
|---|---|---|
| `principal-architect` | Opus | Hard technical decisions |
| `ui-ux-designer` | Opus | All screen design and visual review |
| `security-reviewer` | Opus | Privacy and security review |
| `flutter-developer` | Sonnet | Building features |
| `testing-engineer` | Sonnet | Tests, debugging, performance |
| `documentation-writer` | Haiku | Keeping documents true |

**Skills:** `/feature`, `/ui-design`, `/ui-review`, `/debug`, `/test`, `/security`, `/release-check`, `/audio-pipeline`. `/security` and `/release-check` run only when you type them.

**Hooks**

| When | Script | Effect |
|---|---|---|
| Before reading or editing a file | `protect-files.mjs` | Blocks `.env`, keystores and key files |
| Before a shell command | `guard-commands.mjs` | Asks before recursive deletes, force pushes, hard resets, app uninstalls and similar |
| After editing a Dart file | `check-dart.mjs` | Formats and analyses that file, and reports errors |

These prevent accidents. They match text, so they are not a security barrier.

**Connector:** `.mcp.json` adds the Dart and Flutter server that ships with the Dart SDK. Claude Code asks you to approve it the first time. Context7 is optional and needs your sign-in.

**Permissions:** routine Flutter, Dart and read-only Git commands are allowed. Keep personal rules in `.claude/settings.local.json`, which git ignores.

**Keeping cost down:** short `CLAUDE.md`, details in documents and skills that load on demand, scripts instead of model calls for checks, and agents only for large or separate work.
