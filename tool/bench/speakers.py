"""Who said each word? Compares ways to name speakers on AMI ES2004a, far microphone, with 5 s voice samples.

Every spoken word in the human transcript is checked, overlaps included. "Skipped" repeats the test with one person's
sample missing in turn: their words should become unknown, not someone else's.
"""
import json, sys, time
import xml.etree.ElementTree as ET

import numpy as np
import sherpa_onnx

from bench import RATE, ROOT, load, louder

near, far = (louder(load(ROOT / f"dl/{n}.wav", 1100)) for n in ("near", "far"))
ex = sherpa_onnx.SpeakerEmbeddingExtractor(sherpa_onnx.SpeakerEmbeddingExtractorConfig(model=str(ROOT / "dl/campplus.onnx"), num_threads=4))


def embed(a):
    s = ex.create_stream(); s.accept_waveform(RATE, a); s.input_finished()
    v = np.array(ex.compute(s)); return v / np.linalg.norm(v)


cut = lambda a, s, e: a[max(0, int(s * RATE)):int(e * RATE)]
words = sorted((float(w.get("starttime")), float(w.get("endtime")), who) for who in "ABCD"
               for w in ET.parse(ROOT / f"ami/words/ES2004a.{who}.words.xml").getroot().iter("w")
               if not w.get("punc") and w.get("starttime") and w.get("endtime") and float(w.get("endtime")) < len(far) / RATE)
turns = []
for s, e, who in words:
    if turns and turns[-1][2] == who and s - turns[-1][1] < 0.6: turns[-1][1] = max(e, turns[-1][1])
    else: turns.append([s, e, who])
clean = [t for t in turns if not any(o[2] != t[2] and o[0] < t[1] and o[1] > t[0] for o in turns)]
voice, used = {}, []
for who in "ABCD":
    parts, have = [], 0
    for s, e, w in clean:
        if w == who and e - s >= 1 and have < 5:
            e = min(e, s + 5 - have); parts.append(cut(near, s, e)); have += e - s; used.append((s, e))
    voice[who] = embed(np.concatenate(parts))
words = [w for w in words if not any(s <= w[0] < e for s, e in used)]
alone = lambda w: not any(o[2] != w[2] and o[0] < w[1] and o[1] > w[0] for o in turns)
is_clean = np.array([alone(w) for w in words]); truth = np.array([ord(w[2]) - 65 for w in words]); mid = np.array([(w[0] + w[1]) / 2 for w in words])
V = np.stack([voice[k] for k in "ABCD"])


def report(name, pieces, limits=(0, .2, .25, .3, .35)):
    """pieces: (start, end, similarity to each sample)"""
    starts = np.array([p[0] for p in pieces]); order = np.argsort(starts); pieces = [pieces[i] for i in order]
    idx = []
    for t in mid:
        inside = [i for i, p in enumerate(pieces) if p[0] <= t <= p[1]]
        idx.append(min(inside, key=lambda i: abs((pieces[i][0] + pieces[i][1]) / 2 - t)) if inside
                   else min(range(len(pieces)), key=lambda i: min(abs(pieces[i][0] - t), abs(pieces[i][1] - t))))
    sim = np.array([pieces[i][2] for i in idx])
    for lim in limits:
        pick = np.where(sim.max(1) >= lim, sim.argmax(1), -1)
        ok, bad = (pick == truth), (pick >= 0) & (pick != truth)
        wrong, total = 0, 0
        for miss in range(4):
            s2 = sim.copy(); s2[:, miss] = -9; m = truth == miss
            wrong += (s2.max(1)[m] >= lim).sum(); total += m.sum()
        print(f"{name:26} limit {lim:.2f}: right {100*ok.mean():5.1f}%  wrong {100*bad.mean():5.1f}%  | no overlap: right {100*ok[is_clean].mean():5.1f}% wrong {100*bad[is_clean].mean():5.1f}% | skipped: given to others {100*wrong/total:5.1f}%", flush=True)


def diarize(n, threshold=.5):
    t = time.time()
    d = sherpa_onnx.OfflineSpeakerDiarization(sherpa_onnx.OfflineSpeakerDiarizationConfig(
        segmentation=sherpa_onnx.OfflineSpeakerSegmentationModelConfig(pyannote=sherpa_onnx.OfflineSpeakerSegmentationPyannoteModelConfig(model=str(ROOT / "models/seg/model.int8.onnx")), num_threads=4),
        embedding=sherpa_onnx.SpeakerEmbeddingExtractorConfig(model=str(ROOT / "dl/campplus.onnx"), num_threads=4),
        clustering=sherpa_onnx.FastClusteringConfig(num_clusters=n, threshold=threshold), min_duration_on=.2, min_duration_off=.4))
    r = [(s.start, s.end, s.speaker) for s in d.process(far).sort_by_start_time()]
    print(f"diarize n={n} thr={threshold}: {len(r)} pieces, {len({x[2] for x in r})} voices, {time.time()-t:.0f}s", flush=True)
    return r


def by_cluster(segs):
    sims = {}
    for k in {s[2] for s in segs}:
        long = sorted((s for s in segs if s[2] == k), key=lambda s: s[0] - s[1])[:12]
        v = sum(embed(cut(far, s, e)) * (e - s) for s, e, _ in long); sims[k] = V @ (v / np.linalg.norm(v))
    return [(s, e, sims[k]) for s, e, k in segs]


mode = sys.argv[1]
if mode == "windows":
    for width, hop in ((1.5, .75), (2, .5), (3, .75)):
        t = time.time(); at = np.arange(0, len(far) / RATE - width, hop)
        sim = np.array([V @ embed(cut(far, a, a + width)) for a in at])
        print(f"{len(at)} windows {time.time()-t:.0f}s")
        report(f"windows {width}s", [(a + width/2 - hop/2, a + width/2 + hop/2, s) for a, s in zip(at, sim)], (0, .2, .3))
elif mode == "smooth":
    # Prefer staying with one person: changing speaker costs `switch`; "unknown" scores a fixed `limit`.
    at = np.arange(0, len(far) / RATE - 2, .5)
    saved = ROOT / "windows.npy"
    if saved.exists(): sim = np.load(saved)
    else: sim = np.array([V @ embed(cut(far, a, a + 2)) for a in at]); np.save(saved, sim)

    def path(sc, switch):
        best, back = sc[0].copy(), []
        for row in sc[1:]:
            k = best.argmax(); stay = best >= best[k] - switch
            back.append(np.where(stay, np.arange(len(best)), k)); best = np.where(stay, best, best[k] - switch) + row
        out = [int(best.argmax())]
        for b in reversed(back): out.append(int(b[out[-1]]))
        return np.array(out[::-1])

    for step in (1, 2):
        w, t = sim[::step], at[::step] + 1
        idx = np.abs(t[None] - mid[:, None]).argmin(1)
        for switch in (0, .1, .2, .4, .7):
            for lim in (.0, .1, .2, .3):
                full = np.c_[w, np.full(len(w), lim)]
                pick = path(full, switch)[idx]
                ok, bad = pick == truth, (pick < 4) & (pick != truth)
                wrong = total = 0
                for miss in range(4):
                    f2 = full.copy(); f2[:, miss] = -9; m = truth == miss
                    wrong += (path(f2, switch)[idx][m] < 4).sum(); total += m.sum()
                print(f"every {step*.5}s switch {switch:.1f} limit {lim:.1f}: right {100*ok.mean():5.1f}% wrong {100*bad.mean():5.1f}% | no overlap: right {100*ok[is_clean].mean():5.1f}% wrong {100*bad[is_clean].mean():5.1f}% | skipped: given to others {100*wrong/total:5.1f}%")
elif mode == "known":
    segs = diarize(4)
    report("groups, count known", by_cluster(segs))
    report("each piece alone", [(s, e, V @ embed(cut(far, min(s, (s+e)/2 - .5), max(e, (s+e)/2 + .5)))) for s, e, _ in segs])
else:
    for thr in (.5, .7, .9):
        segs = diarize(-1, thr); report(f"groups, threshold {thr}", by_cluster(segs), (0, .3))
