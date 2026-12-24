"""Score Whisper models on Malayalam, Malayalam-English and English speech.

Usage: python tool/bench/languages.py <parakeet | folder in .cache/ml> [clips per language]
Needs torch, transformers and soundfile in .cache/venv. In .cache/ml: Hugging Face model folders; FLEURS ml_in as dev.tsv and dev/;
CS-FLEURS mms/test Malayalam-English clips in cs/ with cs_metadata.jsonl. English is the far microphone of the AMI meeting.
"""
import json, re, sys, time, unicodedata
import numpy as np
import soundfile
import torch
from transformers import WhisperForConditionalGeneration, WhisperProcessor
from bench import RATE, ROOT, errors, load, louder, reference, words

torch.set_num_threads(4)
name, count = sys.argv[1], int((sys.argv + ["20"])[2])
ML = ROOT / "ml"
CHILLU = {"ണ്\u200d": "ൺ", "ന്\u200d": "ൻ", "ര്\u200d": "ർ", "ല്\u200d": "ൽ", "ള്\u200d": "ൾ"}


def clean(text):
    text = unicodedata.normalize("NFC", text.lower())
    for a, b in CHILLU.items(): text = text.replace(a, b)
    text = re.sub("[\u200b-\u200d*]", "", text)
    return "".join(c if unicodedata.category(c)[0] in "LMN" else " " for c in text).split()


def read(path):
    a, rate = soundfile.read(path, dtype="float32")
    return a if rate == RATE else np.interp(np.arange(0, len(a), rate / RATE), np.arange(len(a)), a).astype(np.float32)


def short(path):  # Whisper hears 30 seconds at a time.
    return soundfile.info(path).duration < 29.5


def malayalam():
    rows = [l.split("\t") for l in (ML / "dev.tsv").read_text(encoding="utf8").splitlines()]
    files = {f.name: f for f in (ML / "dev").rglob("*.wav")}
    seen = {}
    for r in rows:
        if r[1] in files: seen.setdefault(r[0], (files[r[1]], r[2]))  # One reader per sentence.
    return [(f, t) for f, t in seen.values() if short(f)][:count]


def mixed():
    texts = {}
    for l in (ML / "cs_metadata.jsonl").read_text(encoding="utf8").splitlines():
        r = json.loads(l)
        if "mal_eng" in l: texts[re.split(r"[/\\]", r["file_name"])[-1]] = r["text"]
    return [(f, texts[f.name]) for f in sorted((ML / "cs").glob("*.wav")) if f.name in texts and short(f)][:count]


print(name, flush=True)
if name == "parakeet":  # What the app does today with any language.
    import sherpa_onnx
    m = str(ROOT.parent / "assets/models/speech") + "/"
    app = sherpa_onnx.OfflineRecognizer.from_transducer(m + "encoder.int8.onnx", m + "decoder.int8.onnx", m + "joiner.int8.onnx",
        m + "tokens.txt", num_threads=4, model_type="nemo_transducer")

    def hear(audio, language):
        s = app.create_stream(); s.accept_waveform(RATE, audio); app.decode_stream(s)
        return s.result.text
else:
    model = WhisperForConditionalGeneration.from_pretrained(ML / name, torch_dtype=torch.float32).eval()
    try: proc = WhisperProcessor.from_pretrained(ML / name)
    except Exception: proc = WhisperProcessor.from_pretrained(ML / "whisper-small")

    @torch.inference_mode()
    def hear(audio, language):
        x = proc(audio, sampling_rate=RATE, return_tensors="pt").input_features
        model.generation_config.forced_decoder_ids = None
        out = model.generate(x, language=language, task="transcribe", max_new_tokens=440, do_sample=False, num_beams=1)
        return proc.batch_decode(out, skip_special_tokens=True)[0]


for label, clips in (("Malayalam", malayalam()), ("Mixed", mixed())):
    w = [0, 0]; c = [0, 0]; kept = [0, 0]; took = length = 0; shown = []
    for path, text in clips:
        a = read(path); t = time.time(); out = hear(a, "ml"); took += time.time() - t; length += len(a) / RATE
        ref, hyp = clean(text), clean(out)
        w[0] += sum(errors(ref, hyp)); w[1] += len(ref)
        r, h = "".join(ref), "".join(hyp); c[0] += sum(errors(r, h)); c[1] += len(r)
        english = [x for x in ref if re.fullmatch("[a-z']+", x)]; kept[0] += sum(x in hyp for x in english); kept[1] += len(english)
        shown.append((text, out))
    (ML / f"out_{name}_{label}.json").write_text(json.dumps(shown, ensure_ascii=False, indent=1), encoding="utf8")
    more = f", English words kept {100 * kept[0] / kept[1]:.0f}% of {kept[1]}" if kept[1] else ""
    print(f"  {label:9} {len(clips)} clips: words wrong {100 * w[0] / w[1]:.1f}%, letters wrong {100 * c[0] / c[1]:.1f}%{more}, {length / took:.1f}x real time", flush=True)

audio, text = louder(load(ROOT / "dl/far.wav", 300)), []
for a in range(0, len(audio), 25 * RATE): text.append(hear(audio[a:a + 25 * RATE], "en"))
ref, hyp = reference(300), words(" ".join(text))
print(f"  English   5 min of meeting: words wrong {100 * sum(errors(ref, hyp)) / len(ref):.1f}%", flush=True)
