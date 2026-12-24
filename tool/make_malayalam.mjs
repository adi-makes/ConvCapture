// Turns a Whisper model from Hugging Face into a whisper.cpp file, shrunk to 5 bits (q5_0).
// Same arithmetic as whisper.cpp's convert-h5-to-ggml.py followed by whisper-quantize.
// [start] supplies the header and sound filters: whisper.cpp's models/for-tests-ggml-small.bin.
// Its word list is damaged for scripts like Malayalam, so that comes from the model's own [vocabulary].
import { closeSync, openSync, readFileSync, readSync, writeSync } from 'node:fs';

const RENAME = [
  [/^model\./, ''], ['.layers.', '.blocks.'], ['encoder_attn_layer_norm', 'cross_attn_ln'], ['self_attn_layer_norm', 'attn_ln'],
  ['final_layer_norm', 'mlp_ln'], ['encoder_attn', 'cross_attn'], ['self_attn', 'attn'], ['q_proj', 'query'], ['k_proj', 'key'],
  ['v_proj', 'value'], ['out_proj', 'out'], ['fc1', 'mlp.0'], ['fc2', 'mlp.2'], ['embed_tokens', 'token_embedding'],
  ['embed_positions.weight', 'positional_embedding'], ['encoder.layer_norm', 'encoder.ln_post'], ['decoder.layer_norm', 'decoder.ln'],
];
const F32 = 0, F16 = 1, Q5_0 = 6, FILE_TYPE = 2008; // whisper.cpp's numbers.

const float = new Float32Array(1), bits = new Uint32Array(float.buffer);
/** To 16-bit, rounding half to even. Takes and gives raw bits. */
function halfBits(x) {
  const sign = (x >>> 16) & 0x8000;
  const exponent = ((x >>> 23) & 255) - 112;
  let m = x & 0x7fffff;
  if (exponent >= 31) return sign | 0x7c00;
  let shift = 13;
  if (exponent <= 0) {
    if (exponent < -10) return sign;
    m |= 0x800000;
    shift = 14 - exponent;
  }
  const whole = (exponent > 0 ? exponent << 10 : 0) + (m >>> shift);
  const rest = m & ((1 << shift) - 1), middle = 1 << (shift - 1);
  // A carry moves into the exponent, as it should.
  return sign | (whole + (rest > middle || (rest === middle && whole & 1) ? 1 : 0));
}
function half(value) {
  float[0] = value;
  return halfBits(bits[0]);
}
const UNHALF = new Float32Array(65536);
for (let h = 0; h < 65536; h++) UNHALF[h] = unhalf(h);
function unhalf(h) {
  const e = (h >> 10) & 31, m = h & 1023;
  return (h & 0x8000 ? -1 : 1) * (e ? (1 + m / 1024) * 2 ** (e - 15) : m * 2 ** -24);
}

/** 32 values become a 16-bit scale and 32 five-bit steps. */
function shrink(values) {
  const out = Buffer.alloc((values.length / 32) * 22);
  const f = Math.fround;
  for (let b = 0, at = 0; b < values.length; b += 32, at += 22) {
    let max = 0;
    for (let j = 0; j < 32; j++) if (Math.abs(values[b + j]) > Math.abs(max)) max = values[b + j];
    const scale = f(max / -16), inverse = scale ? f(1 / scale) : 0;
    out.writeUInt16LE(half(scale), at);
    let high = 0;
    for (let j = 0; j < 32; j++) {
      const step = Math.min(31, Math.trunc(f(f(values[b + j] * inverse) + 16.5)));
      high |= (step >> 4) << j;
      out[at + 6 + (j % 16)] |= (step & 15) << (j < 16 ? 0 : 4);
    }
    out.writeInt32LE(high, at + 2);
  }
  return out;
}

/** Word pieces are saved with a printable stand-in for each byte that is not. */
function wordList(vocabulary) {
  const bytes = new Map();
  let extra = 256;
  for (let b = 0; b < 256; b++) {
    const printable = (b > 32 && b < 127) || (b > 160 && b !== 173);
    bytes.set(String.fromCodePoint(printable ? b : extra++), b);
  }
  const words = Object.entries(JSON.parse(readFileSync(vocabulary, 'utf8'))).sort((a, b) => a[1] - b[1]);
  const number = (n) => Buffer.from(Int32Array.of(n).buffer);
  return Buffer.concat([number(words.length), ...words.flatMap(([w]) => [number([...w].length), Buffer.from([...w].map((c) => bytes.get(c)))])]);
}

export function makeMalayalam(safetensors, vocabulary, start, target) {
  const from = openSync(safetensors), to = openSync(target, 'w');
  const read = (length, position) => {
    const b = Buffer.alloc(length);
    readSync(from, b, 0, length, position);
    return b;
  };
  try {
    const headerSize = Number(read(8, 0).readBigUInt64LE());
    const tensors = JSON.parse(read(headerSize, 8).toString());
    const head = readFileSync(start);
    const end = 56 + head.readInt32LE(48) * head.readInt32LE(52) * 4;
    head.writeInt32LE(FILE_TYPE, 44);
    writeSync(to, head, 0, end);
    writeSync(to, wordList(vocabulary));

    for (const [name, t] of Object.entries(tensors).sort(([a], [b]) => (a < b ? -1 : 1))) {
      if (name === '__metadata__' || name === 'proj_out.weight') continue;
      if (t.dtype !== 'F32') throw new Error(`${name} is ${t.dtype}, not F32`);
      const as = RENAME.reduce((n, [a, b]) => n.replace(a, b), name);
      const raw = read(t.data_offsets[1] - t.data_offsets[0], 8 + headerSize + t.data_offsets[0]);
      const shape = /conv\d\.bias$/.test(as) ? [t.shape[0], 1] : t.shape;
      const plain = t.shape.length < 2 || as.endsWith('positional_embedding');
      let type = F32, data = raw;
      // Everything passes through 16 bits first, as in whisper.cpp's own converter.
      const input = new Uint32Array(raw.buffer, raw.byteOffset, raw.length / 4);
      const halves = new Uint16Array(input.length), values = new Float32Array(input.length);
      for (let i = 0; i < input.length; i++) values[i] = UNHALF[(halves[i] = halfBits(input[i]))];
      if (plain) {
        data = Buffer.from(values.buffer);
      } else if (t.shape.length === 2) {
        type = Q5_0;
        data = shrink(values);
      } else {
        type = F16;
        data = Buffer.from(halves.buffer);
      }
      const label = Buffer.from(as);
      writeSync(to, Buffer.from(Int32Array.from([shape.length, label.length, type, ...shape.toReversed()]).buffer));
      writeSync(to, label);
      writeSync(to, data);
    }
  } finally {
    closeSync(from);
    closeSync(to);
  }
}
