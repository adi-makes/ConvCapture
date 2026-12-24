# Speech models

Exact files, addresses and checksums: [tool/models.json](../tool/models.json). All are free.

| Job | Model | Size | Licence |
|---|---|---|---|
| Transcription | NVIDIA Parakeet TDT 0.6B v2, int8 | about 660 MB unpacked | CC-BY-4.0: credit NVIDIA in the app |
| Finding speech | Silero VAD | 0.6 MB | MIT |
| Following the sentence read at consent | Zipformer 3.3M GigaSpeech, int8 | 6 MB | Apache-2.0, stated in its README |
| Recognising speakers | 3D-Speaker CAM++ | 30 MB | Apache-2.0, confirmed on its ModelScope page and in the 3D-Speaker project |
| Malayalam | Whisper Small Malayalam (vrclc), q5_0 | 175 MB | Apache-2.0 |
| Telling English from Malayalam | CMU Pronouncing Dictionary | 4 MB | BSD-2-Clause |
| Hearing whether speech is Malayalam | Whisper base, q5_1 | 60 MB | MIT |
| Runtime for Malayalam | whisper.cpp 1.9.6 | 2 MB per processor type | MIT |
| Runtime for the rest | sherpa-onnx | | Apache-2.0 |


## Results, 24 December 2026
One 17-minute meeting with four speakers (AMI ES2004a), on a laptop, using sherpa-onnx 2.0.4. "Near" is a mix of headset microphones. "Far" is one microphone on the table, the closest match to how the app will be used. Lower is better.

**Which model** (same speech detection for both)

| Model | Near | Far | Far words missed |
|---|---|---|---|
| **Parakeet v2** | 18.5% | 33.3% | 25.0% |
| Parakeet Ultra | 19.2% | 35.0% | 25.1% |

That is a tie in practice. v2 was chosen because it is English-only and NVIDIA's own release.

**Why not Whisper or Moonshine?** (same meeting and splitting, `tool/bench/models.py`)

| Model | Near | Far | Speed on the laptop, far | Peak memory |
|---|---|---|---|---|
| **Parakeet v2 (ours)** | **17.5%** | **27.7%** | 18x real time | 1.56 GB |
| Whisper small.en | 24.0% | 36.6% | 4x | 1.53 GB |
| Whisper base.en | 24.7% | 40.0% | 13x | 1.02 GB |
| Moonshine base | not measured | 42.3% | 23x | 0.96 GB |
| Moonshine tiny | 28.8% | 48.3% | 32x | 0.76 GB |
| Streaming Zipformer 20M | not measured | 69.2% | 39x | 0.58 GB |

Parakeet makes a quarter fewer mistakes than the best Whisper tried, at the same memory and several times the speed. The small models would suit phones with little memory, at a clear cost in accuracy. Speeds are rough: other work was running.

**How to split the audio** (Parakeet v2)

| Method | Near | Far | Far words missed |
|---|---|---|---|
| Speech detector on raw audio | 18.5% | 33.3% | 25.0% |
| Even out the volume first | 18.8% | 27.6% | 17.8% |
| **Even volume, widen and join pieces** | **17.5%** | **27.4%** | **17.6%** |
| Fixed 20-second pieces, no detector | 20.4% | 29.1% | 19.0% |

**Decision:** even out the volume, widen each piece by a third of a second, and join pieces less than a second apart, up to 25 seconds. The app must do the same.

**Never give the model more than 25 seconds.** Its memory grows with the length of a piece: 1.25 GB for 25 seconds, 2.1 GB for 60, 3.5 GB for 120. The speech detector's own 20-second limit does not hold when nobody pauses, and the detector slows down too. On 24 December a real 7-minute recording with a 4-minute stretch without a pause made Android end the app twice (2.6 and 2.9 GB), and its transcript took 6.5 minutes. With the detector restarted every 25 seconds and long stretches cut at their quietest moment, the same recording took 73 seconds and 1.50 GB. Accuracy on the test meeting is unchanged (28.2% wrong, names 81.8% right).

**Following the read sentence** (`tool/bench/follow.dart`): in 24 trials with computer voices, half with added noise, all 13 words were followed every time, with unusual names misheard but skipped. With room noise at the level measured on the phone, 10 seconds of noise counted as 0.0 seconds of speech. Loudness alone does not work: that noise passed the old limit. Not yet measured with real voices.

**Naming speakers from a voice sample** (CAM++; sample from close microphones, matched on the table microphone)

| Sample length | Lines named correctly |
|---|---|
| 3 seconds | 18 of 20 |
| **5 seconds** | **14 of 14** |
| 8 seconds | 12 of 12 |

Decision: ask for about 5 seconds. This is a small best-case test: one meeting, four people, and only lines where nobody talked over anyone else. Repeat it with `python tool/bench/voices.py`.

**Finding who said each word** (same meeting, table microphone, 5-second samples, every word counted)

| Method | Right, all words | Right, when one person speaks | Time |
|---|---|---|---|
| Pyannote separation, told there are 4 people | 80.8% | 92.6% | 103 s |
| Pyannote separation, best setting without the count | 80.9% | 92.7% | 76 s |
| Compare every 2 seconds with the samples | 82.8% | 93.6% | 57 s |
| **The same, preferring not to change speaker** | **84.1%** | **95.7%** | about half, one step a second |

Times are with several tests running at once. The last row has no "unknown" limit. The app uses a low one (0.1).

**The app's own names:** 91.8% right when one person speaks (7.4% wrong), 55.0% when people overlap, 80.8% overall. Text accuracy is unchanged. The whole job took 92 seconds instead of 72.

**When someone skips the sample**, the app names only clear matches (limit 0.3). That gives fewer names, about 69% of words instead of 83%. Even so, about 28% of the words of the person who skipped still get somebody else's name. The transcript is best when everyone gives a sample.

Repeat with `python tool/bench/speakers.py windows`, `known`, `auto` or `smooth`, and `score_names.py` for the app's own output.

**The app's own code** on the same far recording: 28.0% wrong, 17.8% missed, 72 seconds for 17 minutes, 1.5 GB at peak, on the laptop. That matches the 27.4% above. Stopping half way and resuming gives identical text.

## How to read these numbers
- Expect roughly one word in four to be wrong, missing or extra with a phone on the table in a lively group. It is better when people are close and take turns. The transcript is a readable draft, which is why editing and replay matter.
- The test is strict. People talk over each other, and the reference includes half-words and asides that nobody would miss.
- It is one meeting, and the splitting method was chosen on that same meeting. Real results will vary.
- Memory peaked at 1.4 to 1.7 GB, including the test's own audio. Laptop speed was about 10 times faster than real time with several tests running together.
- **On a phone** (Nothing A059, 8 GB of RAM, Android 16, profile build, same far recording): about 2 minutes 10 seconds for 17 minutes, or 8 times faster than real time, and no slower with the screen off. Memory peaked at 1.49 GB. The battery sensor rose from 37 to 42 °C over two runs back to back, on USB power. Accuracy matched the laptop: 28.0% wrong words; names right for 91.6% of words when one person speaks and 80.5% overall.

A tester had reported that another int8 file, Parakeet v3, loses most distant speech. Neither file tested here did.

## Malayalam and Malayalam-English
English goes first. Parts that do not come out as English are heard again by the Malayalam model. Measured on 24 December 2026; 15 clips per language is a small sample, so read it as a rough guide.

**Which model** (`tool/bench/languages.py`, full-size models)

| Model | Malayalam, read aloud: words / letters wrong | Malayalam-English: words / letters wrong | English words kept as English | English meeting, far: words wrong |
|---|---|---|---|---|
| **Whisper Small Malayalam (vrclc)** | **48.6% / 11.4%** | 83.7% / 48.7% | 0 of 81 | 42.0% |
| Whisper Small Manglish (jona276) | 105.0% / 44.3% | 89.1% / 53.2% | 20 of 81 | 39.6% |
| Parakeet v2 | writes English letters | writes English letters | 27 of 81 | 31.9% |

The last column uses plain 25-second blocks for every model, so Parakeet scores worse here than in the app (28.2%).

**How well to expect it to work.** Clear Malayalam is readable: most wrong words are one or two letters off. **Switching between languages inside one sentence is still poor**, and English words in a Malayalam sentence come out in Malayalam letters or wrong. A sentence in English followed by one in Malayalam works.

**Telling the languages apart.** Share of the English model's words that are in the dictionary, in 8-second parts with at least four words:

| Speech | Lowest | Middle | Highest |
|---|---|---|---|
| English meeting, far | 90% | 100% | 100% |
| Malayalam | 0% | 32% | 62% |

The app draws the line at 75%. **Words alone are not enough:** in the first real recording the English model wrote nothing at all for the Malayalam, so there were no odd words to notice. Parts with fewer than two words a second are therefore also judged by their sound, with Whisper base's language detection.

Share of parts sent to the Malayalam model. "Roomy" adds computer-made echo and noise, like a phone on a table. 30 to 45 parts per row:

| Speech | Words only (first version) | Words, then sound |
|---|---|---|
| Malayalam, clear, 8 s | 82% | 100% |
| Malayalam, roomy, 8 s | 25% | 75%, or 85% close to clear Malayalam |
| Malayalam, roomy, 4 s | 8% | 48%, or 60% |
| Malayalam-English, computer-made | 67% | 97% |
| English meeting, far and near | 0% | 0% |
| English, Indian speaker, roomy | 0% | 0% |

- The sound must be more like an Indian language than English (over 50%), or over 15% within 30 seconds of clear Malayalam. All Indian languages count, because the model often takes Malayalam for a neighbour.
- It looks at 10 seconds instead of 30: just as accurate, four times faster.
- Whisper tiny missed far more roomy Malayalam (60% against 80% for base).
- On the whole 17-minute English meeting nothing was taken for Malayalam: still 28.2% of words wrong, and 82.2% of words given the right name.

**Roomy Malayalam is now found, but the text is still poor.** With added echo and noise many words are wrong. Speaking close to the phone helps.

**whisper.cpp, not sherpa-onnx.** sherpa-onnx stops after about 6 word pieces a second; Malayalam needs about 25, so sentences were cut short. Adding silence got around that, at half real time on the laptop.

| whisper.cpp setting (353 seconds, laptop, 4 threads) | Malayalam: words / letters wrong | Time |
|---|---|---|
| 8 bits, looks at 30 seconds | 40.3% / 7.5% | 249 s |
| **5 bits, looks at 15 seconds** | **40.9% / 7.9%** | 147 s |
| 5 bits, looks at 10 seconds | 49.7% / 10.1% | 161 s |

Several tests ran at once, so compare times loosely. Parts are at most 8 seconds: whisper.cpp stops after 220 word pieces, about 9 seconds of Malayalam. Its automatic retries are off, because it took good Malayalam for a failure and tried each part eight times.

**In the app**, on the emulator: 150 seconds of English and Malayalam took 51 to 64 seconds. Memory peaks at 1.43 GB for English, then 0.66 GB for Malayalam, because only one is loaded at a time.

On the phone, 315 seconds of English and Malayalam took 153: about 30 for the English step, then about 120 for the stretches heard again. That step takes roughly as long as the Malayalam itself. Memory peaked at 1.20 GB, then 0.52 GB, and the phone went from 37 to 40 °C.

**Known weakness:** Malayalam that happens to sound like English words stays in English letters. On the phone this happened to one of 12 Malayalam lines ("Buffalo Pittsburgh Highway ..."). A stricter limit would harm English sentences with Indian names, so decide this with real conversation.

**About the test audio.** Malayalam is people reading sentences (FLEURS, CC BY 4.0). Malayalam-English is computer-made speech (CS-FLEURS, CC BY-NC 4.0, used only for testing), which sounds unnatural and is probably harder than real talk. No open recording of real Malayalam-English conversation was found: the [Manglish benchmark](https://huggingface.co/datasets/jona276/manglish-asr-benchmark) publishes only text. The word score is also harsh on the Manglish model, because it may write "police" where the answer has the same word in Malayalam letters. Real conversation is needed to know how well this works in practice.

**Not tested:** [Whisper Small Malayalam v2](https://huggingface.co/sajilck/whisper-small-malayalam-v2) (Apache-2.0; its author reports 31.2% of words wrong and warns of lower accuracy on mixed speech) and IndicConformer (MIT). Both are free but need a Hugging Face sign-in and accepting their terms.

## Repeat the test
The app's own code: `dart run tool/bench/app_pipeline.dart <wav> assets/models/speech <output.json> [voice samples folder]`.

To compare models:
1. Download the archives in `tool/models.json` and unpack Parakeet to `.cache/models/v2`. Put `silero_vad.onnx` in `.cache/dl`.
2. From the [AMI corpus](https://groups.inf.ed.ac.uk/ami/download/) (CC BY 4.0), save `ES2004a.Mix-Headset.wav` as `.cache/dl/near.wav` and `ES2004a.Array1-01.wav` as `.cache/dl/far.wav`. Unpack the manual annotations to `.cache/ami`.
3. Create the environment with `python -m venv .cache/venv`, then install `sherpa-onnx` and `numpy` in it.
4. Run it. Five minutes of audio is enough for a quick check; use 17 to compare models.

```powershell
$env:MODE = "pad"; .cache/venv/Scripts/python tool/bench/bench.py .cache/models/v2 17
```
