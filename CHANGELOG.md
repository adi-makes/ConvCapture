# Changelog

## Unreleased
### Fixed
- Malayalam is no longer left out when the English model writes nothing for it
- Long stretches without a pause no longer make the phone run out of memory while writing a transcript
- Transcript progress moves from the start instead of waiting at 0%
- Room noise no longer counts as a voice sample or moves the sound bars

### Added
- Malayalam: parts of a conversation that are not English are written in Malayalam
- The sentence read at consent lights up word by word
- Drag the player to any moment
- Rename or delete a conversation from the list or its own screen
- Speaker names on every line, matched to the voice samples people gave, with one-tap corrections
- Sharing as text, web page or Markdown through Android's share sheet
- English transcripts written on the phone, saved piece by piece and resumed after interruptions
- Replay from any line, corrections, marked moments, and search inside transcripts
- Consent screen: recording stays locked until everyone listed has agreed, with an optional spoken voice sample
- Recording with the screen locked or the app swiped away; pause, marked moments, and asking again when someone joins
- Recordings cut short by a crash are repaired and listed at the next launch
- Conversation list with search, details and complete deletion
- Approved design: light only, black, red and green, Inter font, floating dock
- Internet permission removed and backups disabled, with tests that guard both
- Clickable prototype of all version 1 screens, including spoken consent with a voice sample
- Speech model and voice matching benchmarks on public meeting audio
- Claude Code environment: 6 agents, 8 skills, 3 hooks, Dart and Flutter connector
- Project documentation
