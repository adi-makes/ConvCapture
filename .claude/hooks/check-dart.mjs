// PostToolUse (Edit|Write): format the edited Dart file, then analyse only that file.
import { existsSync, readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { delimiter, join, relative, isAbsolute } from 'node:path';
const input = JSON.parse(readFileSync(0, 'utf8'));
const file = String(input.tool_input?.file_path ?? '');
const root = process.env.CLAUDE_PROJECT_DIR ?? input.cwd ?? process.cwd();
const rel = relative(root, file);
if (!file.endsWith('.dart') || rel.startsWith('..') || isAbsolute(rel) || !existsSync(file)) process.exit(0);

const exe = process.platform === 'win32' ? 'dart.exe' : 'dart';
const dart = (process.env.PATH ?? process.env.Path ?? '').split(delimiter)
  .flatMap((d) => [join(d, 'cache', 'dart-sdk', 'bin', exe), join(d, exe)]).find(existsSync);
const report = (text) => console.log(JSON.stringify({ decision: 'block', reason: text }));
if (!dart) { report('Dart hook: SDK not found on PATH, so this file was not formatted or analysed.'); process.exit(0); }

const run = (...args) => spawnSync(dart, args, { cwd: root, encoding: 'utf8', timeout: 45000 });
const problems = [];
for (const args of [['format', file], ['analyze', file]]) {
  const r = run(...args);
  if (r.status !== 0) problems.push(`dart ${args[0]} failed for ${rel}:\n${(r.stdout + r.stderr || String(r.error)).trim().slice(0, 3000)}`);
}
if (problems.length) report(problems.join('\n\n'));
