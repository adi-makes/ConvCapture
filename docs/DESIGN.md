# Design

Clickable prototype: [prototype.html](design/prototype.html) (open in a browser). **Status: version 2, approved 2026-12-24 and built.** Tapping a line plays it and shows "Fix the text" and "Change name". A name appears once while the same person goes on speaking. Tapping a name asks "Who said this?"; tapping a person in "Everyone who agreed" corrects the spelling. The three dots on a conversation, in the list or when open, offer Rename and Delete; holding a conversation in the list does the same. The player has a handle to drag, and shows the position above the length.

## Idea
Minimal and Apple-inspired: large titles, grouped lists, a floating dock, bottom sheets and quiet motion. One clear action per screen, so nobody needs instructions. Light mode only.

## Colour
Three colours, each with one meaning. Greys only support them.

| Colour | Value | Means |
|---|---|---|
| Black | `#000000` | Text, main buttons, paused screen |
| Red | `#D70015` | Recording, starting a recording, and deleting |
| Green | `#1F7A36` | Agreed, progress, marked moments, switches that are on |
| Mint | `#E6F4EA` | Background of a marked moment |
| Grey text | `#636366` | Supporting text |
| Background, cards, fill, lines | `#F2F2F7` `#FFFFFF` `#E9E9EE` `#D8D8DD` | Surfaces |

Checked text pairs are 4.7:1 or better. Meaning is never carried by colour alone: there is always a word or icon.

## Type and icons
**Inter**, one variable font, free under the SIL Open Font License. Apple's San Francisco font and SF Symbols are not licensed for Android apps. Icons are simple rounded line icons in the same spirit, always with a text label except Back and Play.

| Use | Size, weight |
|---|---|
| Timer | 92, 700, equal-width digits |
| Screen title | 34, 700 |
| Sentence to read aloud | 24, 600 |
| Transcript | 18, 400, line height 1.45 |
| Body | 17 |
| Supporting text | 15 |

## Layout
16 dp side margins, white groups with 22 dp corners, pill-shaped buttons 58 dp high. Every target is at least 44 dp in the prototype and must be 48 dp in the app.

The dock floats at the bottom of the two main screens: Conversations, a large red Record button, Settings.

## Screens

| Screen | One job | States to cover |
|---|---|---|
| Conversations | Record, or open a past one | empty, list, search, no match, still processing, recovered |
| Consent | Everyone agrees and gives a voice sample | no names, waiting (say who for), ready, microphone refused |
| Voice sample | Say one sentence | listening, too quiet or too short (try again), done, skipped |
| Recording | Everyone can tell it is on | recording, paused, interrupted by a call, storage low |
| Processing | Show progress, safe to leave | working, failed with retry |
| Transcript | Read, check, fix, share | everything, marked only, playing, unknown speaker, no speech found |
| Settings | Keep audio or not, licences | |

## Consent and voice sample
1. A person taps **I agree**. Nothing is captured before that tap.
2. They read aloud: "I'm Meera. I agree to this conversation being recorded and turned into text."
3. Words turn green as they are heard. The sound bars stay flat until someone speaks: they show the voice above the background noise.
4. About 5 seconds of speech is enough, or 3 if the whole sentence was read. It never stops in the middle of the sentence. The row shows "Agreed" and "Voice added".

Closing the sheet early does not count as agreeing. **Skip the voice sample** still records agreement, but that person's lines may need naming by hand. If someone joins later, recording pauses until they have done the same.

## Motion
Motion shows where things came from or confirms a tap. Nothing loops except the live sound bars.

| Moment | Motion | Time |
|---|---|---|
| Open or go back | Slide, with the old screen moving behind | 460 ms |
| Start recording | Red grows out of the Start button to fill the screen | 680 ms |
| Sheet | Slides up, and down | 500 / 300 ms |
| Switching dock tabs | Fade | 240 ms |
| Press | Shrinks to 96% and springs back | 350 ms |
| Agreed | Tick draws itself | 450 ms |
| Word heard | Turns from black to green | 260 ms |
| Pause | Red fades to black | 500 ms |

Slides use the curve `cubic-bezier(.32, .72, 0, 1)`. When the phone asks for reduced motion, changes are immediate. Marking a moment and agreeing also give a light vibration.

## Wording
Plain and direct. Buttons say what happens. Errors say what happened and what to do next.
