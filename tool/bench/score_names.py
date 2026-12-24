"""Scores the names in the app's transcript. First run without arguments to cut four 5 s voice samples from the close
microphones into .cache/voices, give that folder to app_pipeline.dart, then run this with its output.json."""
import json, sys, wave
import xml.etree.ElementTree as ET

import numpy as np

from bench import RATE, ROOT, load

words = sorted((float(w.get("starttime")), float(w.get("endtime")), who) for who in "ABCD"
               for w in ET.parse(ROOT / f"ami/words/ES2004a.{who}.words.xml").getroot().iter("w")
               if not w.get("punc") and w.get("starttime") and w.get("endtime"))
turns = []
for s, e, who in words:
    if turns and turns[-1][2] == who and s - turns[-1][1] < 0.6: turns[-1][1] = max(e, turns[-1][1])
    else: turns.append([s, e, who])
clash = lambda s, e, who: any(o[2] != who and o[0] < e and o[1] > s for o in turns)
samples, used = {}, []
for who in "ABCD":
    have = 0; samples[who] = []
    for s, e, w in turns:
        if w == who and e - s >= 1 and have < 5 and not clash(s, e, w):
            e = min(e, s + 5 - have); samples[who].append((s, e)); have += e - s; used.append((s, e))
if len(sys.argv) == 1:
    near = load(ROOT / "dl/near.wav", 1100); (ROOT / "voices").mkdir(exist_ok=True)
    for who, spans in samples.items():
        a = np.concatenate([near[int(s * RATE):int(e * RATE)] for s, e in spans])
        with wave.open(str(ROOT / f"voices/{who}.wav"), "wb") as f:
            f.setparams((1, 2, RATE, 0, "NONE", "")); f.writeframes((a * 32767).astype(np.int16).tobytes())
    sys.exit()
lines = json.load(open(sys.argv[1], encoding="utf8"))
count = {True: [0, 0, 0], False: [0, 0, 0]}
for s, e, who in words:
    if any(a <= s < b for a, b in used): continue
    t = 1000 * (s + e) / 2
    line = next((l for l in lines if l["start"] <= t < l["end"]), None)
    if line: count[clash(s, e, who)][2 if "speaker" not in line else line["speaker"] != who] += 1
for name, c in (("one person speaking", count[False]), ("people overlapping", count[True]), ("all words", [a + b for a, b in zip(count[False], count[True])])):
    n = sum(c); print(f"{name:20} right {100*c[0]/n:5.1f}%  wrong {100*c[1]/n:5.1f}%  unknown {100*c[2]/n:5.1f}%  ({n} words)")
