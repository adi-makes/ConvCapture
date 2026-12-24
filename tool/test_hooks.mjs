// Runs each Claude Code hook with sample input and checks its decision. No real secrets or commands are touched.
import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
const run = (hook, tool_input) => new Promise((done) => {
  const p = spawn(process.execPath, [join(root, '.claude/hooks', hook)], { cwd: root, env: { ...process.env, CLAUDE_PROJECT_DIR: root } });
  let out = '', err = '';
  p.stdout.on('data', (d) => (out += d)); p.stderr.on('data', (d) => (err += d));
  p.on('close', (code) => {
    const j = out.trim() ? JSON.parse(out) : {};
    done({ code, err, decision: j.hookSpecificOutput?.permissionDecision ?? j.decision ?? 'pass', reason: j.reason ?? '' });
  });
  p.stdin.end(JSON.stringify({ cwd: root, tool_input }));
});

const file = (f, want) => ['protect-files.mjs', { file_path: f }, want];
const cmd = (c, want) => ['guard-commands.mjs', { command: c }, want];
const cases = [
  file('D:\\x\\.env', 'deny'), file('/x/.env.local', 'deny'), file('/x/upload.JKS', 'deny'), file('/x/android/key.properties', 'deny'),
  file('/x/.env.example', 'pass'), file('/x/lib/main.dart', 'pass'), file('/x/lib/environment.dart', 'pass'),
  cmd('rm -rf build', 'ask'), cmd('rm -f -r build', 'ask'), cmd('rm --recursive build', 'ask'), cmd('Remove-Item x -Recurse -Force', 'ask'),
  cmd('git reset --hard HEAD~1', 'ask'), cmd('git push --force-with-lease', 'ask'), cmd('git push origin +main', 'ask'), cmd('git clean -fd', 'ask'),
  cmd('git checkout -- .', 'ask'), cmd('git restore .', 'ask'), cmd('adb uninstall app.convocapture', 'ask'), cmd('cat .env', 'ask'), cmd('cat android/key.properties', 'ask'),
  cmd('rm notes.txt', 'pass'), cmd('git push origin main', 'pass'), cmd('git reset HEAD a.dart', 'pass'), cmd('git checkout main', 'pass'),
  cmd('dart format lib', 'pass'), cmd('flutter test', 'pass'), cmd('cat .env.example', 'pass'), cmd('grep -r format lib', 'pass'),
];

const dir = mkdtempSync(join(root, 'tool', 'hooktest-'));
let failed = 0;
const check = (name, ok, detail) => { if (!ok) { failed++; console.log(`FAIL ${name}: ${detail}`); } };
try {
  const messy = join(dir, 'messy.dart'), broken = join(dir, 'broken.dart');
  writeFileSync(messy, 'int   add(int a,int b){return a+b;}\n');
  writeFileSync(broken, 'int wrong() => "text";\n');
  const [results, m, b, other] = await Promise.all([
    Promise.all(cases.map(([h, i]) => run(h, i))),
    run('check-dart.mjs', { file_path: messy }),
    run('check-dart.mjs', { file_path: broken }),
    run('check-dart.mjs', { file_path: join(root, 'README.md') }),
  ]);
  results.forEach((r, i) => check(JSON.stringify(cases[i][1]), r.decision === cases[i][2] && r.code === 0, `wanted ${cases[i][2]}, got ${r.decision} ${r.err}`));
  check('formats Dart', m.decision === 'pass' && readFileSync(messy, 'utf8').startsWith('int add(int a, int b)'), JSON.stringify(m));
  check('reports Dart errors', b.decision === 'block' && /return_of_invalid_type|can't be returned/.test(b.reason), JSON.stringify(b));
  check('ignores non-Dart files', other.decision === 'pass', JSON.stringify(other));
} finally {
  rmSync(dir, { recursive: true });
}
console.log(failed ? `${failed} hook checks failed` : `${cases.length + 3} hook checks passed`);
process.exit(failed ? 1 : 0);
