// Copies the speech models into a debug build on the project emulator. Install the app first.
import { spawnSync } from 'node:child_process';
import { readdirSync } from 'node:fs';
import { join } from 'node:path';

const from = join(import.meta.dirname, '..', 'assets', 'models', 'speech');
const adb = join(process.env.LOCALAPPDATA ?? '', 'Android', 'Sdk', 'platform-tools', 'adb');
const run = (...args) => {
  const r = spawnSync(adb, ['-s', process.argv[2] ?? 'emulator-5554', ...args], { encoding: 'utf8' });
  if (r.status !== 0) throw new Error(r.stderr || r.stdout);
};
const app = (command) => run('shell', `run-as app.convocapture sh -c '${command}'`);

app('mkdir -p files/models');
// version.txt last: the app treats it as "complete".
for (const name of readdirSync(from).sort((a, b) => (a === 'version.txt') - (b === 'version.txt'))) {
  run('push', join(from, name), `/data/local/tmp/${name}`);
  app(`cp /data/local/tmp/${name} files/models/${name}`);
  run('shell', 'rm', `/data/local/tmp/${name}`);
}
console.log('Models copied');
