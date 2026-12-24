"""Compare other free speech models with the app's model on the same meeting, with the same splitting as the app.

Usage: python tool/bench/models.py <parakeet|base.en|small.en|moonshine-tiny|moonshine-base|zipformer> <near|far> [minutes]
Files come from the sherpa-onnx "asr-models" release, unpacked in .cache/whisper/<name>, .cache/moonshine/<size>
and .cache/follow/z20 (streaming-zipformer-en-20M).
"""
import sys, time
import numpy as np
import sherpa_onnx
from bench import RATE, ROOT, errors, load, peak_mb, reference, split, words, louder

name, mic, minutes = sys.argv[1], sys.argv[2], float((sys.argv + ["17"])[3])
if name == "parakeet":
    m = f"{ROOT.parent}/assets/models/speech/"
    model = sherpa_onnx.OfflineRecognizer.from_transducer(m + "encoder.int8.onnx", m + "decoder.int8.onnx", m + "joiner.int8.onnx",
                                                          m + "tokens.txt", num_threads=4, model_type="nemo_transducer")
elif name.startswith("moonshine"):
    d = f"{ROOT}/moonshine/{name.split('-')[1]}/"
    model = sherpa_onnx.OfflineRecognizer.from_moonshine(d + "preprocess.onnx", d + "encode.int8.onnx", d + "uncached_decode.int8.onnx",
                                                         d + "cached_decode.int8.onnx", d + "tokens.txt", num_threads=4)
elif name == "zipformer":
    d, end = f"{ROOT}/follow/z20/", "-epoch-99-avg-1"
    model = sherpa_onnx.OnlineRecognizer.from_transducer(d + "tokens.txt", f"{d}encoder{end}.int8.onnx", f"{d}decoder{end}.onnx",
                                                         f"{d}joiner{end}.int8.onnx", num_threads=4)
else:
    d = next((ROOT / "whisper" / name).rglob(f"{name}-encoder.int8.onnx")).parent
    model = sherpa_onnx.OfflineRecognizer.from_whisper(str(d / f"{name}-encoder.int8.onnx"), str(d / f"{name}-decoder.int8.onnx"),
                                                       str(d / f"{name}-tokens.txt"), language="en", num_threads=4)
audio = load(ROOT / f"dl/{mic}.wav", minutes * 60)
spans = []
for a, b in split(audio, "pad"):  # Whisper cannot take more than 30 seconds.
    while b - a > 25 * RATE:
        spans.append((a, a + 25 * RATE)); a += 25 * RATE
    spans.append((a, b))
audio, start, text = louder(audio), time.time(), []
for a, b in spans:
    s = model.create_stream(); s.accept_waveform(RATE, audio[a:b])
    if name == "zipformer":  # Streaming: give it a moment of silence to finish the last word.
        s.accept_waveform(RATE, np.zeros(RATE // 2, np.float32)); s.input_finished()
        while model.is_ready(s): model.decode_stream(s)
        text.append(model.get_result(s))
    else:
        model.decode_stream(s); text.append(s.result.text)
took = time.time() - start
hyp = words(" ".join(text))
ref = reference(minutes * 60)
s, d, i = errors(ref, hyp)
print(f"{name:9} {mic:4} wrong {100 * (s + d + i) / len(ref):.1f}%  missed {100 * d / len(ref):.1f}%  added {100 * i / len(ref):.1f}%  "
      f"{minutes * 60 / took:.1f}x real time  peak {peak_mb():.0f} MB", flush=True)
