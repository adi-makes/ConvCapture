// PreToolUse (Read|Edit|Write|NotebookEdit): block secrets and signing material.
import { readFileSync } from 'node:fs';
const input = JSON.parse(readFileSync(0, 'utf8'));
const path = String(input.tool_input?.file_path ?? input.tool_input?.notebook_path ?? '').replaceAll('\\', '/');
const name = path.split('/').pop().toLowerCase();
const secret =
  (/^\.env(\..+)?$/.test(name) && name !== '.env.example') ||
  /\.(jks|keystore|p12|pfx|pem)$/.test(name) ||
  ['key.properties', 'credentials.json', '.credentials.json', 'id_rsa', 'id_ed25519'].includes(name);
if (secret) {
  console.log(JSON.stringify({ hookSpecificOutput: {
    hookEventName: 'PreToolUse', permissionDecision: 'deny',
    permissionDecisionReason: `${name} holds secrets or signing keys. The user must handle it themselves.`,
  } }));
}
