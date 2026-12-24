"""Can one short voice sample put the right name on each line? Tested on AMI meeting ES2004a.

Each speaker's sample comes from the close microphones, like speaking near the phone. It is then matched against
that person's later speech on the distant table microphone. Pieces where people overlap are left out, so this is
a best case: the app must also find the speaker changes itself.
"""

import xml.etree.ElementTree as ET

import numpy as np
import sherpa_onnx

from bench import RATE, ROOT, load, louder

near, far = (louder(load(ROOT / f"dl/{n}.wav", 1100)) for n in ("near", "far"))
ex = sherpa_onnx.SpeakerEmbeddingExtractor(sherpa_onnx.SpeakerEmbeddingExtractorConfig(
    model=str(ROOT / "dl/campplus.onnx"), num_threads=4))


def embed(audio):
    s = ex.create_stream(); s.accept_waveform(RATE, audio); s.input_finished()
    v = np.array(ex.compute(s)); return v / np.linalg.norm(v)


words = []
for who in "ABCD":
    for w in ET.parse(ROOT / f"ami/words/ES2004a.{who}.words.xml").getroot().iter("w"):
        if not w.get("punc") and w.get("starttime") and w.get("endtime"):
            words.append((float(w.get("starttime")), float(w.get("endtime")), who))
words.sort()
turns = []
for s, e, who in words:
    if turns and turns[-1][2] == who and s - turns[-1][1] < 0.6:
        turns[-1][1] = max(e, turns[-1][1])
    else:
        turns.append([s, e, who])
clean = [t for t in turns if not any(o[2] != t[2] and o[0] < t[1] and o[1] > t[0] for o in turns)]
cut = lambda a, s, e: a[int(s * RATE):int(e * RATE)]

for seconds in (3, 5, 8):
    voice, used = {}, set()
    for who in "ABCD":
        parts, have = [], 0
        for i, (s, e, w) in enumerate(clean):
            if w == who and e - s >= 1 and have < seconds:
                e = min(e, s + seconds - have); parts.append(cut(near, s, e)); have += e - s; used.add(i)
        voice[who] = embed(np.concatenate(parts))
    for low, high in ((1, 2), (2, 99)):
        tests = [t for i, t in enumerate(clean) if i not in used and low <= t[1] - t[0] < high]
        hits = sum(max(voice, key=lambda k: voice[k] @ embed(cut(far, s, e))) == w for s, e, w in tests)
        print(f"sample {seconds}s, lines {low}-{high}s: {hits}/{len(tests)} named correctly ({100 * hits / len(tests):.0f}%)")
