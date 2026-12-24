// Puts the pinned speech models in assets/models/speech, checking every file against tool/models.json.
// Archives already in .cache/dl are reused. Run once before a release build: node tool/get_models.mjs
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createReadStream, createWriteStream, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, copyFileSync, rmSync, writeFileSync } from 'node:fs';
import { basename, join } from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';

const root = join(import.meta.dirname, '..');
const cache = join(root, '.cache', 'dl');
const out = join(root, 'assets', 'models', 'speech');
const NEEDED = ['transcription', 'speech detection', 'speaker recognition', 'following a sentence'];

const sha256 = async (file) => {
  const hash = createHash('sha256');
  await pipeline(createReadStream(file), hash);
  return hash.digest('hex');
};
const matches = async (file, sha) => existsSync(file) && (await sha256(file)) === sha;

async function download(url, sha) {
  const local = { 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8.tar.bz2': 'v2-int8.tar.bz2', '3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx': 'campplus.onnx' };
  const file = join(cache, local[basename(url)] ?? basename(url));
  if (await matches(file, sha)) return file;
  console.log(`Downloading ${basename(url)}`);
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  await pipeline(Readable.fromWeb(res.body), createWriteStream(`${file}.part`));
  if (!(await matches(`${file}.part`, sha))) throw new Error(`${basename(url)} does not match its checksum`);
  renameSync(`${file}.part`, file);
  return file;
}

async function install(model) {
  if (!model.files) {
    const target = join(out, basename(model.url));
    if (!(await matches(target, model.archive.sha256))) copyFileSync(await download(model.url, model.archive.sha256), target);
    return;
  }
  const good = await Promise.all(Object.entries(model.files).map(([name, f]) => matches(join(out, f.as ?? name), f.sha256)));
  if (good.every(Boolean)) return;
  const archive = await download(model.url, model.archive.sha256);
  const names = Object.keys(model.files).map((n) => `${basename(model.url, '.tar.bz2')}/${n}`);
  // Unpacked apart first: two models both have a "tokens.txt".
  const temp = mkdtempSync(join(out, '..', 'unpack-'));
  try {
    // Relative paths: GNU tar reads "D:" as a remote host.
    const run = spawnSync('tar', ['-xjf', `../../../.cache/dl/${basename(archive)}`, '--strip-components=1', ...names], { cwd: temp, stdio: 'inherit' });
    if (run.status !== 0) throw new Error('Could not unpack a speech model');
    for (const [name, f] of Object.entries(model.files)) {
      if (!(await matches(join(temp, name), f.sha256))) throw new Error(`${name} does not match its checksum`);
      renameSync(join(temp, name), join(out, f.as ?? name));
    }
  } finally {
    rmSync(temp, { recursive: true });
  }
}

mkdirSync(cache, { recursive: true });
mkdirSync(out, { recursive: true });
const models = JSON.parse(readFileSync(join(root, 'tool', 'models.json'), 'utf8')).models.filter((m) => NEEDED.includes(m.role));
await Promise.all(models.map(install));
// The app unpacks again only when this changes.
const version = createHash('sha256').update(models.map((m) => m.archive.sha256).join()).digest('hex').slice(0, 12);
writeFileSync(join(out, 'version.txt'), version);
console.log(`Speech models ready (${version})`);
