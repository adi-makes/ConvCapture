# Speech models

Exact files, addresses and checksums: [tool/models.json](../tool/models.json). All are free.

| Job | Model | Size | Licence |
|---|---|---|---|
| Transcription | NVIDIA Parakeet TDT 0.6B v2, int8 | about 660 MB unpacked | CC-BY-4.0: credit NVIDIA in the app |
| Finding speech | Silero VAD | 0.6 MB | MIT |
| Recognising speakers | 3D-Speaker CAM++ | 30 MB | Apache-2.0, confirmed on its ModelScope page and in the 3D-Speaker project |
| Runtime | sherpa-onnx | | Apache-2.0 |


## Results, 24 December 2026
One 17-minute meeting with four speakers (AMI ES2004a), on a laptop, using sherpa-onnx 2.0.4. "Near" is a mix of headset microphones. "Far" is one microphone on the table, the closest match to how the app will be used. Lower is better.

**Which model** (same speech detection for both)

| Model | Near | Far | Far words missed |
|---|---|---|---|
| **Parakeet v2** | 18.5% | 33.3% | 25.0% |
| Parakeet Ultra | 19.2% | 35.0% | 25.1% |

That is a tie in practice. v2 was chosen because it is English-only and NVIDIA's own release.

**How to split the audio** (Parakeet v2)

| Method | Near | Far | Far words missed |
|---|---|---|---|
| Speech detector on raw audio | 18.5% | 33.3% | 25.0% |
| Even out the volume first | 18.8% | 27.6% | 17.8% |
| **Even volume, widen and join pieces** | **17.5%** | **27.4%** | **17.6%** |
| Fixed 20-second pieces, no detector | 20.4% | 29.1% | 19.0% |

**Decision:** even out the volume, widen each piece by a third of a second, and join pieces less than a second apart, up to 25 seconds. The app must do the same.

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
- Memory peaked at 1.4 to 1.7 GB, including the test's own audio. Laptop speed was about 10 times faster than real time with several tests running together. **Phone speed and memory are not measured yet.**

A tester had reported that another int8 file, Parakeet v3, loses most distant speech. Neither file tested here did.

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
