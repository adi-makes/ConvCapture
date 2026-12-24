"""Compare a speech model on one public AMI meeting (near and far microphones).

Usage: python tool/bench/bench.py <model_dir> [minutes] [wav ...]
Set MODE to compare ways of splitting speech: vad (default), vad-gain (quiet audio made louder first),
pad (louder, detected speech widened and merged into longer pieces), chunks (louder, no detector).
Reports word error rate, missed-word rate, speed and peak memory. Desktop speed does not predict phone speed.
"""
import os, re, sys, time, wave
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
import sherpa_onnx

ROOT = Path(__file__).resolve().parents[2] / ".cache"
RATE = 16000


def words(text):
    text = re.sub(r"[^a-z0-9' ]", " ", text.lower().replace("-", " "))
    drop = {"um", "uh", "mm", "hmm", "mhm", "uhm", "mmhmm", "'kay"}
    return [w for w in text.split() if w not in drop]


def reference(end):
    items = []
    for f in (ROOT / "ami/words").glob("ES2004a.*.words.xml"):
        for w in ET.parse(f).getroot().iter("w"):
            if w.get("punc") or not w.get("starttime") or not w.text:
                continue
            t = float(w.get("starttime"))
            if t < end:
                items.append((t, w.text))
    return words(" ".join(t for _, t in sorted(items)))


def errors(ref, hyp):
    """Levenshtein alignment; returns (substitutions, deletions, insertions)."""
    d = [list(range(len(hyp) + 1))]
    for i, r in enumerate(ref, 1):
        up, row = d[-1], [i]
        for j, h in enumerate(hyp, 1):
            row.append(min(up[j - 1] + (r != h), up[j] + 1, row[-1] + 1))
        d.append(row)
    i, j, s, dl, ins = len(ref), len(hyp), 0, 0, 0
    while i or j:
        if i and j and d[i][j] == d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]):
            s += ref[i - 1] != hyp[j - 1]; i -= 1; j -= 1
        elif i and d[i][j] == d[i - 1][j] + 1:
            dl += 1; i -= 1
        else:
            ins += 1; j -= 1
    return s, dl, ins


def load(path, seconds):
    with wave.open(str(path)) as w:
        assert w.getframerate() == RATE and w.getnchannels() == 1 and w.getsampwidth() == 2
        return np.frombuffer(w.readframes(int(seconds * RATE)), np.int16).astype(np.float32) / 32768


def peak_mb():
    import ctypes
    from ctypes import wintypes

    class Counters(ctypes.Structure):
        _fields_ = [("cb", wintypes.DWORD), ("faults", wintypes.DWORD)] + [(f"s{i}", ctypes.c_size_t) for i in range(8)]

    c = Counters(); c.cb = ctypes.sizeof(c)
    k = ctypes.windll.kernel32
    k.GetCurrentProcess.restype = wintypes.HANDLE
    k.K32GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD]
    k.K32GetProcessMemoryInfo(k.GetCurrentProcess(), ctypes.byref(c), c.cb)
    return c.s0 / 1e6


def louder(audio):
    """Even out volume in 1 s blocks, without lifting near-silence by more than 20x."""
    n = len(audio) // RATE + 1
    rms = np.array([np.sqrt(np.mean(audio[i * RATE:(i + 1) * RATE] ** 2) + 1e-10) if i * RATE < len(audio) else 1e-5 for i in range(n)])
    rms = np.maximum.reduce([np.roll(rms, k) for k in (-2, -1, 0, 1, 2)])
    gain = np.minimum(0.08 / rms, 20)
    return np.clip(audio * np.interp(np.arange(len(audio)), (np.arange(n) + 0.5) * RATE, gain), -1, 1).astype(np.float32)


def split(audio, mode):
    if mode != "vad":
        audio = louder(audio)
    if mode == "chunks":
        return [(i, min(i + 20 * RATE, len(audio))) for i in range(0, len(audio), 20 * RATE)]
    cfg = sherpa_onnx.VadModelConfig()
    cfg.silero_vad.model = str(ROOT / "dl/silero_vad.onnx")
    cfg.silero_vad.threshold = 0.3
    cfg.silero_vad.min_silence_duration = 0.4
    cfg.silero_vad.max_speech_duration = 20
    cfg.sample_rate = RATE
    vad = sherpa_onnx.VoiceActivityDetector(cfg, buffer_size_in_seconds=60)
    spans = []

    def drain():
        while not vad.empty():
            spans.append((vad.front.start, vad.front.start + len(vad.front.samples))); vad.pop()

    for i in range(0, len(audio), 512):
        vad.accept_waveform(audio[i:i + 512]); drain()
    vad.flush(); drain()
    if mode != "pad":
        return spans
    merged = []
    for i, j in spans:
        i, j = max(0, i - RATE // 3), min(len(audio), j + RATE // 3)
        if merged and i - merged[-1][1] < RATE and j - merged[-1][0] < 25 * RATE:
            merged[-1] = (merged[-1][0], j)
        else:
            merged.append((max(i, merged[-1][1]) if merged else i, j))
    return merged


def main():
    model = Path(sys.argv[1])
    seconds = float(sys.argv[2]) * 60 if len(sys.argv) > 2 else 300
    wavs = sys.argv[3:] or [str(ROOT / "dl/near.wav"), str(ROOT / "dl/far.wav")]
    pick = lambda name: str(next(p for p in model.glob(f"{name}*.onnx")))
    rec = sherpa_onnx.OfflineRecognizer.from_transducer(
        encoder=pick("encoder"), decoder=pick("decoder"), joiner=pick("joiner"),
        tokens=str(model / "tokens.txt"), num_threads=4, model_type="nemo_transducer")
    ref = reference(seconds)
    for path in wavs:
        audio = load(path, seconds)
        text, start = [], time.time()
        spans = split(audio, os.environ.get("MODE", "vad"))
        if os.environ.get("MODE", "vad") != "vad":
            audio = louder(audio)
        for i, j in spans:
            s = rec.create_stream(); s.accept_waveform(RATE, audio[i:j]); rec.decode_stream(s)
            text.append(s.result.text)
        speech = sum(j - i for i, j in spans)
        took = time.time() - start
        hyp = words(" ".join(text))
        s, d, n = errors(ref, hyp)
        print(f"{model.name:6} {os.environ.get('MODE', 'vad'):8} {Path(path).stem:5} WER {100 * (s + d + n) / len(ref):5.1f}%  missed {100 * d / len(ref):5.1f}%  "
              f"words {len(hyp)}/{len(ref)}  speech {speech / RATE:.0f}s of {len(audio) / RATE:.0f}s  RTF {took / (len(audio) / RATE):.3f}  peak {peak_mb():.0f} MB", flush=True)
        print("   ", " ".join(text)[:350], flush=True)


if __name__ == "__main__":
    main()
