// PreToolUse (Bash|PowerShell): ask before destructive commands and secret access.
// A safety net against accidents, not a security boundary.
import { readFileSync } from 'node:fs';
const cmd = String(JSON.parse(readFileSync(0, 'utf8')).tool_input?.command ?? '');
const rules = [
  [/\brm\s+(?:-\S+\s+)*-(?:[a-z]*r|-recursive)/i, 'deletes folders recursively'],
  [/\b(?:Remove-Item|ri|rmdir|rd|del)\b[^|;\n]*(?:-Recurse\b|-r\b|\/s\b)/i, 'deletes folders recursively'],
  [/\bfind\b[^|;\n]*\s-delete\b/i, 'deletes files in bulk'],
  [/\bgit\b[^|;&\n]*\breset\b[^|;&\n]*--hard/i, 'discards uncommitted work'],
  [/\bgit\b[^|;&\n]*\bclean\b[^|;&\n]*\s-[a-z]*f/i, 'deletes untracked files'],
  [/\bgit\b[^|;&\n]*\bpush\b[^|;&\n]*(?:\s--force|\s-f\b|\s\+\S)/i, 'rewrites remote history'],
  [/\bgit\b[^|;&\n]*\b(?:checkout|restore)\b[^|;&\n]*\s(?:--\s+)?\.(?:\s|$)/i, 'discards local changes'],
  [/\b(?:mkfs|diskpart|Format-Volume|Clear-Disk)\b|\bformat\s+[a-z]:/i, 'can erase a disk'],
  [/\bDROP\s+(?:TABLE|DATABASE)\b/i, 'destroys a database'],
  [/\badb\b[^|;\n]*(?:\buninstall\b|\bpm\s+clear\b)/i, 'erases app recordings on the device'],
  [/\bemulator\b[^|;\n]*-wipe-data/i, 'erases the emulator'],
  [/(?:^|[\s"'\/\\=<])(?:\.env(?!\.example)(?:\.\w+)?|key\.properties|[\w.-]+\.(?:jks|keystore|p12|pfx))(?=$|[\s"';|)])/i, 'touches secrets or signing keys'],
];
const hit = rules.find(([re]) => re.test(cmd));
if (hit) {
  console.log(JSON.stringify({ hookSpecificOutput: {
    hookEventName: 'PreToolUse', permissionDecision: 'ask',
    permissionDecisionReason: `This command ${hit[1]}. Confirm before it runs.`,
  } }));
}
