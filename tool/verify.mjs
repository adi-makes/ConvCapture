// Full project check. Independent checks run at the same time; any failure fails the run.
import { spawn } from 'node:child_process';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
const checks = {
  format: 'dart format --output=none --set-exit-if-changed lib test',
  analyze: 'flutter analyze --no-pub lib test',
  test: 'flutter test --no-pub',
  hooks: 'node tool/test_hooks.mjs',
};
const results = await Promise.all(Object.entries(checks).map(([name, command]) => new Promise((done) => {
  const started = Date.now();
  const p = spawn(command, { cwd: root, shell: true });
  let out = '';
  p.stdout.on('data', (d) => (out += d)); p.stderr.on('data', (d) => (out += d));
  p.on('close', (code) => done({ name, code, out, seconds: ((Date.now() - started) / 1000).toFixed(1) }));
})));
for (const r of results) {
  console.log(`${r.code === 0 ? 'PASS' : 'FAIL'} ${r.name} (${r.seconds}s)`);
  if (r.code !== 0) console.log(r.out.trim());
}
process.exit(results.every((r) => r.code === 0) ? 0 : 1);
